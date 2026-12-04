import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// One row of a list of things to tap: a check, a party that waits, a booked table. A soft card with a badge
/// at its front, a name, a line under it, and what stands at its end (the row's next step, or an arrow).
///
/// Every such list has rows of one measure, so that as many fit on a screen as can be read and touched
/// (docs/how-much-fits.md): [minHeight] tall where the line under the name fits on one line, [gap] apart. A
/// row whose words wrap grows by the lines it needs; nothing on it is cut short. What stands at its end
/// keeps the full height of a thing to touch (48), which is what sets [minHeight].
///
/// Where the end would leave the words less than [leastWords] (a small phone with large type and a wide
/// button), it goes under them, at the row's end, and the words have the whole width.
class RowCard extends StatelessWidget {
  const RowCard({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.onTap,
  });

  /// A row whose words fit on one line each.
  static const minHeight = 60.0;

  /// Between one row and the next, and between two rows side by side.
  static const gap = 6.0;

  /// The side of the badge at a row's front.
  static const badge = 40.0;

  /// The least the words keep beside what stands at the row's end, in type of the usual size; larger type
  /// asks for as much more.
  static const leastWords = 96.0;

  final Widget leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;

  /// Null while the row cannot be opened (its list is busy with another row).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    final trailing = this.trailing;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        if (subtitle != null) ...[const SizedBox(height: 2), subtitle],
      ],
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: trailing == null
                      ? words
                      : _WordsAndEnd(
                          least: MediaQuery.textScalerOf(context).scale(leastWords),
                          direction: Directionality.of(context),
                          children: [words, trailing],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row's words and what stands at its end: side by side, the words taking what the end leaves, or the end
/// under the words where it would leave them less than [least].
///
/// A layout of its own because a row has to say how tall it will be before it is laid out (two checks side
/// by side are one height), which a widget that only looks at its width while it is built cannot.
class _WordsAndEnd extends MultiChildRenderObjectWidget {
  const _WordsAndEnd({required this.least, required this.direction, required super.children})
    : assert(children.length == 2);

  final double least;
  final TextDirection direction;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWordsAndEnd(least, direction);

  @override
  void updateRenderObject(BuildContext context, _RenderWordsAndEnd renderObject) => renderObject
    ..least = least
    ..direction = direction;
}

class _Place extends ContainerBoxParentData<RenderBox> {}

class _RenderWordsAndEnd extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _Place>, RenderBoxContainerDefaultsMixin<RenderBox, _Place> {
  _RenderWordsAndEnd(this._least, this._direction);

  /// Between the words and what stands beside them, and between the words and what stands under them.
  static const _beside = 8.0;
  static const _under = 4.0;

  double _least;
  set least(double value) {
    if (value == _least) return;
    _least = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  RenderBox get _words => firstChild!;
  RenderBox get _end => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Place) child.parentData = _Place();
  }

  /// The width the words have in a row [width] wide whose end is [end] wide, and whether the end stands
  /// beside them there.
  (double, bool) _room(double width, double end) {
    final left = width - end - _beside;
    return left >= _least ? (left, true) : (width, false);
  }

  double _tall(double words, double end, bool beside) => beside ? math.max(words, end) : words + _under + end;

  double _heightAt(double width, double Function(RenderBox child, double width) tall) {
    if (!width.isFinite) return _tall(tall(_words, width), tall(_end, width), true);
    final end = math.min(_end.getMaxIntrinsicWidth(double.infinity), width);
    final (room, beside) = _room(width, end);
    return _tall(tall(_words, room), tall(_end, end), beside);
  }

  @override
  double computeMinIntrinsicHeight(double width) => _heightAt(width, (child, w) => child.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) => _heightAt(width, (child, w) => child.getMaxIntrinsicHeight(w));

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_words.getMinIntrinsicWidth(double.infinity), _end.getMinIntrinsicWidth(double.infinity));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _words.getMaxIntrinsicWidth(double.infinity) + _beside + _end.getMaxIntrinsicWidth(double.infinity);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final end = _end.getDryLayout(BoxConstraints(maxWidth: width));
    final (room, beside) = _room(width, end.width);
    final words = _words.getDryLayout(BoxConstraints.tightFor(width: room));
    return constraints.constrain(Size(width, _tall(words.height, end.height, beside)));
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth, 'a row card stands in a list, which says how wide it is');
    final width = constraints.maxWidth;
    _end.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final end = _end.size;
    final (room, beside) = _room(width, end.width);
    _words.layout(BoxConstraints.tightFor(width: room), parentUsesSize: true);
    final words = _words.size;
    size = constraints.constrain(Size(width, _tall(words.height, end.height, beside)));
    final ltr = _direction == TextDirection.ltr;
    (_words.parentData! as _Place).offset = Offset(
      beside && !ltr ? end.width + _beside : 0,
      beside ? (size.height - words.height) / 2 : 0,
    );
    (_end.parentData! as _Place).offset = Offset(
      ltr ? width - end.width : 0,
      beside ? (size.height - end.height) / 2 : words.height + _under,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
