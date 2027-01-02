import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../words.dart' show unbroken;
import 'unbroken_text.dart';

// What a box says about what is typed in it moves nothing (the owner, 2026-12-01: '"At least 7 digits" phone
// number text causes the elements below to shift down when it appears and then shift back up when it
// disappears'). Typing is a person's own act, but the line it brings is not what they asked for: the box
// under it and the buttons move while a finger is on its way to them. docs/nothing-shifts.md, "Under a box".
//
// Four ways, by how dear the room is where the box stands:
//
//  * a line that is always there: `helperText: words ?? ' '`. For a dialog, where one line costs little;
//  * the box's own label says it, and there is no line at all ([SaysInLabel]). For a row of the menu editor,
//    a price typed over the menu, a fee in an order's details: places with no line to spare;
//  * what the hub says of what was typed (who is at a number) goes in room that is kept once it was needed
//    ([KeptRoom]);
//  * help that takes two or three lines on a phone, and that other words take the place of by themselves,
//    stands in the room of the tallest of them from the start ([LineUnderBox]).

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

/// The line under a box whose words change by themselves, whole and in room that is kept: the help of a box
/// (`InputDecoration.helper`), or what is wrong with what is typed (`InputDecoration.error`, [mistake]).
///
/// The words take the lines they need and are never cut with dots. The line is as tall as the tallest of
/// [also] at the width it has, whatever it says now: [also] is every sentence that can come to stand here
/// without the person asking (the hub's note in place of the help, the help that a mistake's few words
/// take the place of). So nothing under the box moves when one takes the place of another, on a phone
/// where they wrap as on a tablet where each is one line. The room is measured, in the letters and the size
/// of type the line is drawn in, and nothing is drawn for it: no hidden copy for a test to find or for a
/// screen reader to say (docs/nothing-shifts.md, "Under a box").
class LineUnderBox extends StatelessWidget {
  const LineUnderBox(this.words, {super.key, this.also = const [], this.mistake = false});

  /// What the line says now.
  final String words;

  /// What else it can come to say: the room is that of the tallest of these and [words].
  final List<String> also;

  /// The words say what is wrong: they are drawn as the box draws a mistake (it hands its line that look).
  /// Otherwise they are drawn as the help under a box is.
  final bool mistake;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = mistake
        ? DefaultTextStyle.of(context).style
        : theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return _TallestOf(
      sentences: [for (final it in also) unbroken(it)],
      style: style,
      direction: Directionality.of(context),
      scaler: MediaQuery.textScalerOf(context),
      child: UnbrokenText(words, style: style),
    );
  }
}

/// [child], at least as tall as the tallest of [sentences] laid out at the width [child] has.
class _TallestOf extends SingleChildRenderObjectWidget {
  const _TallestOf({
    required this.sentences,
    required this.style,
    required this.direction,
    required this.scaler,
    required super.child,
  });

  final List<String> sentences;
  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTallestOf(sentences, style, direction, scaler);

  @override
  void updateRenderObject(BuildContext context, _RenderTallestOf renderObject) =>
      renderObject.measures(sentences, style, direction, scaler);
}

class _RenderTallestOf extends RenderProxyBox {
  _RenderTallestOf(this._sentences, this._style, this._direction, this._scaler);

  List<String> _sentences;
  TextStyle _style;
  TextDirection _direction;
  TextScaler _scaler;

  void measures(List<String> sentences, TextStyle style, TextDirection direction, TextScaler scaler) {
    if (listEquals(sentences, _sentences) && style == _style && direction == _direction && scaler == _scaler) return;
    _sentences = sentences;
    _style = style;
    _direction = direction;
    _scaler = scaler;
    markNeedsLayout();
  }

  /// How tall the tallest of the sentences is in a line [width] wide.
  double _tallest(double width) {
    var tallest = 0.0;
    for (final sentence in _sentences) {
      final painter = TextPainter(
        text: TextSpan(text: sentence, style: _style),
        textDirection: _direction,
        textScaler: _scaler,
      )..layout(maxWidth: width);
      tallest = math.max(tallest, painter.height);
      painter.dispose();
    }
    return tallest;
  }

  /// What [child] is told: as it was told, and never less tall than the tallest sentence where there is
  /// that much height to have.
  BoxConstraints _withRoom(BoxConstraints constraints) => constraints.copyWith(
    minHeight: math.max(constraints.minHeight, math.min(_tallest(constraints.maxWidth), constraints.maxHeight)),
  );

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = _withRoom(constraints).smallest;
      return;
    }
    child.layout(_withRoom(constraints), parentUsesSize: true);
    size = child.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child?.getDryLayout(_withRoom(constraints)) ?? _withRoom(constraints).smallest;

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) =>
      child?.getDryBaseline(_withRoom(constraints), baseline);

  @override
  double computeMinIntrinsicHeight(double width) => math.max(super.computeMinIntrinsicHeight(width), _tallest(width));

  @override
  double computeMaxIntrinsicHeight(double width) => math.max(super.computeMaxIntrinsicHeight(width), _tallest(width));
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
