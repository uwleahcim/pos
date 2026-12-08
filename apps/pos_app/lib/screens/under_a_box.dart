import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

// What a box says about what is typed in it moves nothing (the owner, 2026-12-01: '"At least 7 digits" phone
// number text causes the elements below to shift down when it appears and then shift back up when it
// disappears'). Typing is a person's own act, but the line it brings is not what they asked for: the box
// under it and the buttons move while a finger is on its way to them. docs/nothing-shifts.md, "Under a box".
//
// Three ways, by how dear the room is where the box stands:
//
//  * a line that is always there: `helperText: words ?? ' '`. For a dialog, where one line costs little;
//  * the box's own label says it, and there is no line at all ([SaysInLabel]). For a row of the menu editor,
//    a price typed over the menu, a fee in an order's details: places with no line to spare;
//  * what the hub says of what was typed (who is at a number) goes in room that is kept once it was needed
//    ([KeptRoom]).

/// A box that says what is wrong with what is typed in it without a line under it.
extension SaysInLabel on InputDecoration {
  /// This decoration while what is typed is [wrong] (null: nothing is, and it is as it was): the label on
  /// the box's edge says it, and the box and its label take the colour of a mistake. No line comes under
  /// the box, so nothing under it moves when the words come and when they go.
  ///
  /// Only for a box whose label can be done without for a moment: what is wrong stands in its place. And
  /// only for an outlined box, as all of the app's are (`PosTheme`): words on the edge of an outline take
  /// no room, while a box with a line under it alone would put them inside and grow by them.
  ///
  /// The words stay on the edge when the box is left, also where it is empty and that is what is wrong (a
  /// price box that was emptied): a label goes into an empty box that is left, at the size of what is
  /// typed, and there "Not a price" is cut short in a box made for a price.
  InputDecoration saying(String? wrong) =>
      // (an error of no size puts the box in the colour of a mistake and takes no room: Flutter gives the
      // line under a box room only where it has a height)
      wrong == null
      ? this
      : copyWith(labelText: wrong, error: const SizedBox.shrink(), floatingLabelBehavior: FloatingLabelBehavior.always);
}

/// Room for lines that come by themselves under what was typed: who the hub says is at a number, their
/// points, their tags. They come with the hub's answer and go with the next digit, so room they took once
/// is never given back: this is as tall as the tallest it ever held while the app runs, under [name], and
/// never less than [least]. What it holds stands at its top.
///
/// The first time the lines are taller than anything before them, they still make their room (once, on a
/// terminal that never showed such a guest); after that it is there from the start, and a place that says
/// less (no points, no tags) keeps no empty room for them.
class KeptRoom extends StatelessWidget {
  const KeptRoom({super.key, required this.name, this.least = 0, required this.child});

  /// The place the room is of: one name for each, as the room is remembered by it.
  final String name;

  /// The room known to be needed from the start.
  final double least;

  final Widget child;

  static final _tallest = <String, double>{};

  /// As a terminal that was just started: no room is remembered.
  @visibleForTesting
  static void forget() => _tallest.clear();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: math.max(least, _tallest[name] ?? 0)),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      heightFactor: 1,
      child: _Measured(
        onHeight: (tall) {
          if (tall > (_tallest[name] ?? 0)) _tallest[name] = tall;
        },
        child: child,
      ),
    ),
  );
}

/// Says how tall its child was laid out. Nothing is built again for it: the height is only kept for the
/// next time the room is drawn.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) => renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}
