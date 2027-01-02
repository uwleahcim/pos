import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'second_touch.dart' show SecondTouch;

/// How the app scrolls, on every screen (`main.dart` hands it to the app; docs/window-size.md, "The mouse's
/// wheel"). It is Material's way, and two things more for a mouse with a wheel, which a Mac has and a
/// tablet has not:
///
/// - **A row that runs sideways** (the chips over the settings, the rooms over the floor map, the days of
///   the book) is moved by the wheel while the mouse is over it. A finger swipes such a row; a wheel only
///   turns up and down, and before this it did nothing there. Where a list under the mouse can itself move
///   up or down with the wheel, the list takes it, as it always did: a row in a list does not catch a page
///   that is being scrolled past it.
/// - **Whatever scrolls says so** to [WheelBesideAList], which moves a page's list for a wheel turned
///   beside it and has to know that the mouse is over nothing that scrolls.
///
/// Nothing here is asked for by a screen: a row or a list made the usual way gets it.
class PosScrollBehavior extends MaterialScrollBehavior {
  const PosScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    final built = super.buildScrollbar(context, child, details);
    // (the context is the scrollable's own: it is what builds its bar)
    final state = context is StatefulElement ? context.state : null;
    return state is ScrollableState ? _Wheel(of: state, child: built) : built;
  }
}

/// The wheel over one thing that scrolls: see [PosScrollBehavior].
class _Wheel extends StatelessWidget {
  const _Wheel({required this.of, required this.child});

  final ScrollableState of;
  final Widget child;

  void _turned(BuildContext context, PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    TakesTheWheel._took(event);
    if (axisDirectionToAxis(of.axisDirection) != Axis.horizontal) return;
    // A mouse's wheel only: a trackpad that speaks in these events has a sideways of its own.
    if (event.kind != PointerDeviceKind.mouse || _flipped(context)) return;
    final turn = event.scrollDelta;
    if (turn.dy == 0 || turn.dy.abs() < turn.dx.abs()) return;
    if (_turnsPages(of.position.physics) || context.findAncestorWidgetOfExactType<EditableText>() != null) return;
    final by = axisDirectionIsReversed(of.axisDirection) ? -turn.dy : turn.dy;
    if (!wheelMoves(of, by)) return;
    // a list this row stands in goes first, while it has somewhere to go
    for (var list = _listAround(of); list != null; list = _listAround(list)) {
      if (wheelMoves(list, axisDirectionIsReversed(list.axisDirection) ? -turn.dy : turn.dy)) return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      if (!of.mounted || !wheelMoves(of, by)) return;
      of.position.pointerScroll(by);
      (event as PointerScrollEvent).respond(allowPlatformDefault: false);
    });
  }

  /// Shift is held, or whatever key turns the wheel sideways here: the row already takes that itself.
  static bool _flipped(BuildContext context) {
    final keys = ScrollConfiguration.of(context).pointerAxisModifiers;
    return HardwareKeyboard.instance.logicalKeysPressed.any(keys.contains);
  }

  /// Pages that are turned one at a time (a calendar's months, the tabs of a check on a phone) are not a
  /// row to move a little: a wheel's notch would leave one between two pages and it would spring back.
  static bool _turnsPages(ScrollPhysics? physics) {
    for (var p = physics; p != null; p = p.parent) {
      if (p is PageScrollPhysics) return true;
    }
    return false;
  }

  static ScrollableState? _listAround(ScrollableState inner) {
    for (
      var outer = inner.context.findAncestorStateOfType<ScrollableState>();
      outer != null;
      outer = outer.context.findAncestorStateOfType<ScrollableState>()
    ) {
      if (axisDirectionToAxis(outer.axisDirection) == Axis.vertical) return outer;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Listener(onPointerSignal: (event) => _turned(context, event), child: child);
}

/// Around something that takes the mouse's wheel for itself (a map that grows and shrinks with it): a wheel
/// turned over it is its own, and [WheelBesideAList] leaves the page's list where it is. Something new that
/// listens for the wheel stands in one of these.
class TakesTheWheel extends StatelessWidget {
  const TakesTheWheel({super.key, required this.child});

  final Widget child;

  static void _took(PointerSignalEvent event) {
    if (event is PointerScrollEvent) WheelBesideAList._overSomething[event.original ?? event] = true;
  }

  @override
  Widget build(BuildContext context) => Listener(onPointerSignal: _took, child: child);
}

/// Whether a wheel turned [by] would move what [scrollable] shows: it is one a finger could move, and it is
/// not already at the end the wheel turns towards.
bool wheelMoves(ScrollableState scrollable, double by) {
  final position = scrollable.position;
  if (by == 0 || !position.hasContentDimensions || !position.hasPixels) return false;
  if (!position.physics.shouldAcceptUserOffset(position)) return false;
  final to = math.min(math.max(position.pixels + by, position.minScrollExtent), position.maxScrollExtent);
  return to != position.pixels;
}

/// Around a page: the mouse's wheel, turned beside the page's list, moves the list (docs/window-size.md,
/// "The mouse's wheel").
///
/// On a wide window a page's list is a column in the middle, or stands beside a rail of sections, and the
/// rest of the window is empty ground. A finger never rests there; a mouse does, and its wheel did nothing
/// until it was moved over the column. The wheel now moves the list from anywhere level with it, as a
/// window on a Mac scrolls wherever in it the mouse is.
///
/// - Only on **a page with one list**. With two (a check beside the menu, a list of dishes beside one
///   dish's page) the wheel moves the one the mouse is over and no other: which was meant cannot be told.
/// - Only **level with the list**: over the top bar or a bar at the bottom nothing moves, as before.
/// - Only where the mouse is over **nothing that scrolls itself**. Over a list that has reached its end
///   the wheel does nothing more, as before.
///
/// `PosPageRoute` puts it around every screen the app pushes, and `main.dart` around the first one.
class WheelBesideAList extends StatelessWidget {
  const WheelBesideAList({super.key, required this.child});

  final Widget child;

  /// The turns of the wheel that came over something that scrolls ([PosScrollBehavior] notes them on their
  /// way up to the page), whether or not it moved for them.
  static final Expando<bool> _overSomething = Expando<bool>();

  void _turned(BuildContext context, PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _overSomething[event.original ?? event] == true) return;
    if (_Wheel._flipped(context)) return; // turned sideways with a key: no list goes sideways
    final list = _oneList(context);
    if (list == null) return;
    final by = axisDirectionIsReversed(list.axisDirection) ? -event.scrollDelta.dy : event.scrollDelta.dy;
    if (!wheelMoves(list, by) || !_level(list, event)) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      if (!list.mounted || !wheelMoves(list, by)) return;
      list.position.pointerScroll(by);
      (event as PointerScrollEvent).respond(allowPlatformDefault: false);
    });
  }

  /// The page's list, where it has exactly one that shows: lists inside it are its own (a box of several
  /// lines, a list of rows that is dragged into order), and so is whatever a part of the page keeps built
  /// while it is put away.
  static ScrollableState? _oneList(BuildContext page) {
    ScrollableState? one;
    var several = false;
    void look(Element element) {
      if (several) return;
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if (widget is EditableText) return;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState && axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
          several = one != null;
          one = state;
          return;
        }
      }
      element.visitChildren(look);
    }

    page.visitChildElements(look);
    return several ? null : one;
  }

  /// The mouse is level with [list], and at that height the list is what a touch on it would reach: it is
  /// not under something lying over the page, nor a part of the page that is not shown.
  static bool _level(ScrollableState list, PointerScrollEvent event) {
    final box = list.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    final at = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    if (event.position.dy < at.top || event.position.dy >= at.bottom) return false;
    final found = SecondTouch.standsAt(Offset(at.center.dx, event.position.dy), event.viewId);
    return found.path.any((entry) => entry.target == box);
  }

  @override
  Widget build(BuildContext context) => Listener(onPointerSignal: (event) => _turned(context, event), child: child);
}
