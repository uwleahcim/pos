import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the second tap of a double tap from what the first one brought (docs/a-second-tap.md).
///
/// Whoever taps twice in a row means one thing: what was there for the first tap. By the second one something
/// else may stand in that place: the box that came up, the page it opened, the next ticket that moved up where
/// Done was. Nobody can have seen that yet, so for its first moment ([soon]) it takes no touch at that place.
/// And a box, a sheet or a menu that has only just come up is not shut by a touch beside it, wherever that lands:
/// nobody opens one to shut it in the same breath; the finger was on its way to something else.
///
/// What is still what it was takes every tap, however fast: two of a dish, a number typed twice. So does the key
/// beside it, and whatever the finger went elsewhere for. Only what is either on or off, open or shut, picked or not,
/// is turned once: turned back in the same breath it would be as if nobody had touched it. It is known by what a
/// screen reader is told of it (`Semantics`: `toggled`, `checked` or `expanded`, or a `selected` that the first tap
/// turned), so a control the app draws itself says that, for both. A button that says it by its name is in [Turns].
/// And the arrow back of a page goes one step back ([ArrowBack]).
///
/// It sits once around the whole app, outside everything that hears a touch (see `main.dart`), so a touch it keeps
/// back is heard by nothing: no box is shut by it, no button lights up, no text box loses the cursor. What
/// scrolls is not kept back: the wheel, two fingers on a trackpad, a finger that is drawn over the screen; and
/// what came under the finger because somebody scrolled is no surprise to them.
class SecondTouch extends SingleChildRenderObjectWidget {
  const SecondTouch({super.key, required this.opened, required Widget super.child});

  /// Which box came up last: the same object stands in the app's `navigatorObservers`.
  final NewBoxes opened;

  /// How long something has to have stood there to be tapped: less than it takes to see it and to decide, and as
  /// long as the two taps of a double tap are apart at the most.
  static const soon = kDoubleTapTimeout;

  /// How far from the first tap the second one lands at the most: a finger's breadth.
  static const near = 44.0;

  /// How long the place of a tap is looked at: what it brings may have to come from the hub first.
  static const watched = Duration(seconds: 3);

  static bool _asked = false;

  /// What stands at [position], for whoever only asks and does not touch: the keyboard's focus, which goes to what
  /// the finger that is just going up has tapped ([TapTakesFocus]), or the wheel, which looks for the list beside the
  /// mouse. Asked of Flutter itself, a question right after a tap would be taken for the second one, and be told that
  /// nothing is there.
  static HitTestResult standsAt(Offset position, int viewId) {
    final hit = HitTestResult();
    _asked = true;
    try {
      WidgetsBinding.instance.hitTestInView(hit, position, viewId);
    } finally {
      _asked = false;
    }
    return hit;
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSecondTouch(opened);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSecondTouch).opened = opened;
}

/// A button that becomes another one as it is pressed, in the same place: **Hold** and **Resume**, **Show** and
/// **Hide**. Of two taps in a row it takes one ([SecondTouch]): the second would undo the first, and a caller who was
/// to be put on hold would hear every word.
///
/// What is on or off, open or shut, picked or not says that in its `Semantics` instead, and a screen reader hears it
/// too. This is for the button that says it by its name.
class Turns extends SingleChildRenderObjectWidget {
  const Turns({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTurns();
}

class _RenderTurns extends RenderProxyBox {}

/// The sign of the arrow back in a page's bar; the app's theme gives it to all of them (`PosTheme`).
///
/// The arrow is one and the same button wherever its press leads: from a conversation to the list of the texts, and
/// from there out of them. Of two taps in a row it takes one ([SecondTouch]), which is one step back.
class ArrowBack extends SingleChildRenderObjectWidget {
  // (Flutter's own sign for the device: without a theme of its own it would be this one again)
  const ArrowBack({super.key})
    : super(
        child: const ActionIconTheme(data: ActionIconThemeData(), child: BackButtonIcon()),
      );

  static Widget sign(BuildContext context) => const ArrowBack();

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderArrowBack();
}

class _RenderArrowBack extends RenderProxyBox {}

/// The box, the sheet or the menu that came up last, for as long as nobody can have seen it.
class NewBoxes extends NavigatorObserver {
  PopupRoute<Object?>? _box;
  Timer? _seen;

  void _forget() {
    _seen?.cancel();
    _box = null;
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    _forget();
    if (route is! PopupRoute<Object?>) return;
    _box = route;
    // (its moment begins with the first picture of it, however long that one took to draw)
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (identical(_box, route)) _seen = Timer(SecondTouch.soon, _forget);
    });
  }

  /// Whether a touch that lands on [hit] is beside the box that has only just come up: on the screens, and not on it.
  /// (What stands over all screens, the banner of a call, is neither.)
  bool _missed(List<HitTestEntry> hit) {
    final box = _box?.subtreeContext?.findRenderObject();
    final screens = navigator?.overlay?.context.findRenderObject();
    if (box == null || screens == null) return false;
    var onAScreen = false;
    for (final entry in hit) {
      if (identical(entry.target, box)) return false;
      if (identical(entry.target, screens)) onAScreen = true;
    }
    return onAScreen;
  }
}

/// What lies under a touch that came too soon: it hears the wheel, and nothing of the touch.
class _Unheard extends BoxHitTestEntry {
  _Unheard(super.target, super.localPosition, this.under);

  final List<HitTestEntry> under;

  /// It is a touch, from the finger's going down to its going up.
  bool touch = false;
}

class _RenderSecondTouch extends RenderProxyBox {
  _RenderSecondTouch(this.opened);

  NewBoxes opened;

  Offset? _at; // where the last touch went down, while that place is looked at
  int? _finger; // which one
  RenderObject? _there; // what takes a tap in that place
  bool? _wasPicked; // and whether that was picked as the touch went down
  bool _new = false; // and that it has only just come up there
  bool _now = false; // the touch itself was only just now
  Timer? _seen, _past, _over;
  bool _looks = false;

  List<HitTestEntry> _under(Offset at) {
    final hit = BoxHitTestResult();
    super.hitTest(hit, position: at);
    return [...hit.path];
  }

  /// What takes the tap of a finger that lands on [hit]: whatever listens for one, the foremost.
  static RenderObject? _tapped(List<HitTestEntry> hit) {
    for (final entry in hit) {
      if (entry.target case final RenderPointerListener listens when !_isATip(listens)) return listens;
    }
    return null;
  }

  /// Whether [listens] is a tooltip: it waits for a finger that stays, to say what a button is for, and takes no tap.
  /// It may lie inside the button, and then be smaller than that: a chip's, by the chip's frame.
  static bool _isATip(RenderPointerListener listens) => switch (listens.child) {
    final RenderSemanticsAnnotations says => says.properties.tooltip != null,
    _ => false,
  };

  /// What [wanted] says of the thing that takes the tap of a finger that lands on [hit], the first that says
  /// anything: what it is made of (a row, by the switch at its end) or what it stands in, as a switch does.
  static T? _said<T extends Object>(List<HitTestEntry> hit, T? Function(RenderObject part) wanted) {
    RenderPointerListener? tapped;
    for (final entry in hit) {
      switch (entry.target) {
        case final RenderPointerListener listens when !_isATip(listens):
          // (a switch listens for a tap and, around that, for a finger that pushes it over: both are the switch.
          // What is larger is what the thing lies on.)
          if (tapped != null) {
            if (listens.size != tapped.size) return null;
          } else {
            tapped = listens;
            if (_madeOf(listens, wanted) case final said?) return said;
          }
        case final RenderObject around when tapped != null:
          if (wanted(around) case final said?) return said;
      }
    }
    return null;
  }

  static T? _madeOf<T extends Object>(RenderObject thing, T? Function(RenderObject part) wanted) {
    T? said;
    thing.visitChildren((part) {
      // (a button of its own says it for itself)
      if (said != null || part is RenderPointerListener && !_isATip(part) || part is _RenderTurns) return;
      said = wanted(part) ?? _madeOf(part, wanted);
    });
    return said;
  }

  /// Whether what is tapped is either on or off, open or shut, or a button that becomes another one or leads to
  /// another place as it is pressed.
  static bool _turns(List<HitTestEntry> hit) =>
      _said(hit, (part) {
        if (part is _RenderTurns || part is _RenderArrowBack) return true;
        if (part is! RenderSemanticsAnnotations) return null;
        final said = part.properties;
        return said.toggled != null || said.checked != null || said.expanded != null ? true : null;
      }) ??
      false;

  /// Whether what is tapped is picked, where it says so at all: a chip, a row of a list.
  static bool? _picked(List<HitTestEntry> hit) =>
      _said(hit, (part) => part is RenderSemanticsAnnotations ? part.properties.selected : null);

  /// Whether a touch at [at], which lands on [hit], is the second of two for what the first one brought.
  bool _tooSoon(Offset at, List<HitTestEntry> hit) =>
      opened._missed(hit) ||
      (at - (_at ?? Offset.infinite)).distance <= SecondTouch.near &&
          (_new || _now && identical(_tapped(hit), _there) && (_turns(hit) || _picked(hit) != _wasPicked));

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (SecondTouch._asked || !_new && !_now && opened._box == null) return super.hitTest(result, position: position);
    final under = _under(position);
    if (!_tooSoon(position, under)) return super.hitTest(result, position: position);
    result.add(_Unheard(this, position, under));
    // (a mouse goes on lighting what it stands on)
    for (final one in under) {
      if (one.target case final RenderMouseRegion lit) result.add(HitTestEntry(lit));
    }
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (entry is _Unheard) {
      if (event is PointerDownEvent) entry.touch = true;
      if (entry.touch) return;
      for (final one in entry.under) {
        if (one.target is! RenderMouseRegion) one.target.handleEvent(event.transformed(one.transform), one);
      }
    }
    switch (event) {
      case PointerDownEvent():
        _look(event.localPosition, event.pointer);
      case PointerMoveEvent() when event.pointer == _finger && (event.localPosition - _at!).distance > kTouchSlop:
      case PointerSignalEvent() || PointerPanZoomStartEvent():
        _forget(); // somebody scrolls: what comes under the finger now is what they look at
    }
  }

  void _look(Offset at, int finger) {
    _forget();
    _at = at;
    _finger = finger;
    final under = _under(at);
    _there = _tapped(under);
    _wasPicked = _picked(under);
    _now = true;
    _past = Timer(SecondTouch.soon, () => _now = false);
    _over = Timer(SecondTouch.watched, _forget);
    _afterThisPicture();
  }

  /// Looks at the place again once the next picture is drawn; nothing is drawn for it.
  void _afterThisPicture() {
    if (_looks) return;
    _looks = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _looks = false;
      final at = _at;
      if (at == null || !attached) return;
      final there = _tapped(_under(at));
      if (!identical(there, _there)) {
        _there = there;
        _new = true;
        _seen?.cancel();
        _seen = Timer(SecondTouch.soon, () => _new = false);
      }
      _afterThisPicture();
    });
  }

  void _forget() {
    _seen?.cancel();
    _past?.cancel();
    _over?.cancel();
    _at = _finger = _there = _wasPicked = null;
    _new = _now = false;
  }

  @override
  void detach() {
    _forget();
    opened._forget();
    super.detach();
  }
}
