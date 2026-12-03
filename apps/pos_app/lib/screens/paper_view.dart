import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../print_log.dart';

/// A paper as it came out of a printer, drawn on the screen from the steps the hub wrote down
/// ([PaperStep]): the same lines, big where the paper is big, white on black where the paper is, the rules,
/// logos, 2D barcodes and gaps, and a torn edge where the printer cut. Several papers of one job (an order's
/// bag labels) stand one under the other.
///
/// It is a picture of the paper, so it is paper in a dark room too, and its letters are a printer's: one
/// width each, forty-eight to the line on 80 mm paper (thirty-two on 58 mm), sized to the paper's width.
///
/// With a search ([find]) the words it was searched for are marked wherever the paper has them, as with a
/// marker pen.
class PaperView extends StatefulWidget {
  const PaperView({super.key, required this.pages, this.width = 340, this.find});

  final List<List<PaperStep>> pages;

  /// How wide an 80 mm paper is drawn at most, before the reader's text size.
  final double width;

  /// The search whose words are marked on the paper; none without.
  final PrintFind? find;

  static const paper = Color(0xFFFFFEFA);
  static const ink = Color(0xFF1A1A1A);

  /// The marker a search's words are marked with, and the words on it: on the paper and in the lines of
  /// the log, the same in a light room and a dark one.
  static const marker = Color(0xFFFFD84D);
  static const marked = TextStyle(backgroundColor: marker, color: ink);

  /// How many letters fit on a line of an 80 mm paper, and how wide a letter of the paper's kind is for
  /// its size.
  static const columns = 48;
  static const _advance = 0.602;
  static const _margin = 12.0;

  @override
  State<PaperView> createState() => _PaperViewState();
}

class _PaperViewState extends State<PaperView> {
  Widget? _drawn; // the paper as it was last drawn, for [_scale]
  double? _scale;

  @override
  void didUpdateWidget(PaperView old) {
    super.didUpdateWidget(old);
    if (!identical(old.pages, widget.pages) || old.find != widget.find || old.width != widget.width) _drawn = null;
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    if (scale != _scale) _drawn = null;
    _scale = scale;
    final (pages, width, find) = (widget.pages, widget.width, widget.find);
    return _drawn ??= LayoutBuilder(
      builder: (context, box) {
        final wide80 = box.maxWidth.isFinite ? box.maxWidth.clamp(160.0, width * scale) : width * scale;
        final letter = (wide80 - 2 * PaperView._margin) / PaperView.columns;
        return MediaQuery.withNoTextScaling(
          child: SizedBox(
            width: wide80,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (n, page) in pages.indexed) ...[
                  if (n > 0) const SizedBox(height: 10),
                  _Sheet(steps: page, letter: letter, fullWidth: wide80, find: find),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A line's words with the places a search found on it ([hits], first to last) in the [marked] style, and
/// the rest as it was.
List<InlineSpan> markedSpans(String words, List<TextRange> hits, {TextStyle marked = PaperView.marked}) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final hit in hits) {
    if (hit.start > at) spans.add(TextSpan(text: words.substring(at, hit.start)));
    spans.add(TextSpan(text: words.substring(hit.start, hit.end), style: marked));
    at = hit.end;
  }
  if (at < words.length) spans.add(TextSpan(text: words.substring(at)));
  return spans;
}

/// One paper: its steps down to the cut.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.steps, required this.letter, required this.fullWidth, this.find});

  final List<PaperStep> steps;

  /// How wide one letter of the paper's ordinary size is drawn.
  final double letter;
  final double fullWidth;
  final PrintFind? find;

  int get _pageColumns {
    for (final step in steps) {
      if (step.kind == 'paper' && step.columns > 0) return step.columns;
    }
    return PaperView.columns;
  }

  TextStyle _style(PaperStep step, {bool inverted = false}) {
    final scale = switch (step.effectiveSize) {
      'small' => 0.75,
      'large' => 2.0,
      'xlarge' => 2.8,
      _ => 1.0,
    };
    final size = letter / PaperView._advance * scale;
    return TextStyle(
      fontFamily: 'Menlo',
      fontFamilyFallback: const ['monospace', 'Roboto Mono', 'Courier New', 'Courier'],
      fontSize: size,
      height: 1.25,
      fontWeight: step.bold ? FontWeight.w700 : FontWeight.w400,
      color: inverted ? PaperView.paper : PaperView.ink,
      letterSpacing: 0,
    );
  }

  static TextAlign _textAlign(PaperStep step) => switch (step.effectiveAlign) {
    'center' => TextAlign.center,
    'right' => TextAlign.end,
    _ => TextAlign.start,
  };

  /// Words of the paper, with the places a search found on them marked.
  static Widget _words(String words, TextStyle style, List<TextRange> hits, {TextAlign align = TextAlign.start}) =>
      hits.isEmpty
      ? Text(words, style: style, textAlign: align)
      : Text.rich(
          TextSpan(children: markedSpans(words, hits)),
          style: style,
          textAlign: align,
        );

  Widget _maybeTall(PaperStep step, Widget child) {
    if (step.effectiveSize != 'tall') return child;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: letter * 0.38),
      child: Transform.scale(scaleY: 1.65, scaleX: 1.0, child: child),
    );
  }

  Widget _line(PaperStep step, {bool parentInverted = false}) {
    final effInvert = step.invert ^ parentInverted;
    final words = _maybeTall(
      step,
      _words(
        step.text.isEmpty ? ' ' : step.text,
        _style(step, inverted: effInvert),
        find?.on(step.text) ?? const [],
        align: _textAlign(step),
      ),
    );
    if (!step.invert) return SizedBox(width: double.infinity, child: words);
    return Container(width: double.infinity, color: parentInverted ? PaperView.paper : PaperView.ink, child: words);
  }

  Widget _columns(PaperStep step, int cols, {bool parentInverted = false}) {
    final (left, right) = find?.across(step.text, step.right) ?? const (<TextRange>[], <TextRange>[]);
    final effInvert = step.invert ^ parentInverted;
    final style = _style(step, inverted: effInvert);
    final row = _maybeTall(
      step,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _words(step.text, style, left)),
          SizedBox(width: letter),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: letter * cols * 0.6),
            child: _words(step.right, style, right, align: TextAlign.end),
          ),
        ],
      ),
    );
    if (!step.invert) return row;
    return Container(width: double.infinity, color: parentInverted ? PaperView.paper : PaperView.ink, child: row);
  }

  Widget _graphic(PaperStep step, double innerWidth, {bool parentInverted = false}) {
    if (step.gridWidth <= 0 || step.gridHeight <= 0 || step.bits.isEmpty) return const SizedBox.shrink();
    Uint8List raw;
    try {
      raw = base64Decode(step.bits);
    } on FormatException {
      return const SizedBox.shrink();
    }
    final isBarcode = step.kind == 'barcode';
    final narrow = innerWidth < 190;
    final frac = switch (step.graphicSize) {
      'small' => isBarcode ? (narrow ? 0.55 : 0.34) : 0.35,
      'large' => isBarcode ? (narrow ? 0.96 : 0.68) : 0.80,
      'full' => 1.0,
      _ => isBarcode ? (narrow ? 0.80 : 0.48) : 0.55,
    };
    final targetW = (innerWidth * frac).clamp(32.0, innerWidth);
    final aspect = step.sym == 'pdf417' && isBarcode
        ? (step.gridHeight * 3.0) / math.max(1, step.gridWidth)
        : step.gridHeight / math.max(1, step.gridWidth);
    final targetH = (targetW * aspect).clamp(16.0, innerWidth * 1.5);
    final alignment = switch (step.effectiveAlign) {
      'left' => Alignment.centerLeft,
      'right' => Alignment.centerRight,
      _ => Alignment.center,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: alignment,
        child: SizedBox(
          width: targetW,
          height: targetH,
          child: CustomPaint(
            painter: _MonoGridPainter(
              bytes: raw,
              cols: step.gridWidth,
              rows: step.gridHeight,
              inkColor: parentInverted ? PaperView.paper : PaperView.ink,
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(PaperStep step, int pageCols, double innerWidth, double rowHeight) {
    if (step.cells.isEmpty) return const SizedBox.shrink();
    final totalFlex = step.cells.fold<int>(0, (sum, c) => sum + c.flex.clamp(1, 12)).clamp(1, 96);
    final framed = step.border == 'box' || step.border == 'grid';
    final topBottom = framed || step.border == 'top_bottom';
    final anyInverted = step.cells.any((c) => c.invert);
    final pxPerDot = innerWidth / math.max(1, pageCols * 12);
    final gapPx = (step.gap * pxPerDot).clamp(0.0, 24.0);
    final mainAxis = switch (step.valign) {
      'center' => MainAxisAlignment.center,
      'bottom' => MainAxisAlignment.end,
      _ => MainAxisAlignment.start,
    };

    final rowChildren = <Widget>[];
    for (final (i, cell) in step.cells.indexed) {
      final fl = cell.flex.clamp(1, 12);
      final padX = (framed || cell.invert) ? (math.max(6, step.padding) * pxPerDot).clamp(4.0, 14.0) : 0.0;
      final padY = (framed || cell.invert)
          ? (math.max(6, step.padding) * pxPerDot).clamp(4.0, 12.0)
          : (step.padding * 0.5 * pxPerDot).clamp(0.0, 6.0);
      final approxBoxW = innerWidth * (fl / totalFlex);
      final cellInnerW = math.max(28.0, approxBoxW - 2 * padX);
      final cellCols = math.max(6, (pageCols * fl) ~/ totalFlex);
      final subWidgets = _buildStepWidgets(
        cell.steps,
        cols: cellCols,
        innerWidth: cellInnerW,
        rowHeight: rowHeight,
        parentInverted: cell.invert,
      );
      rowChildren.add(
        Expanded(
          flex: fl,
          child: Container(
            color: cell.invert ? PaperView.ink : null,
            padding: EdgeInsets.symmetric(horizontal: padX, vertical: padY),
            child: Column(
              mainAxisAlignment: mainAxis,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: subWidgets,
            ),
          ),
        ),
      );
      if (i < step.cells.length - 1) {
        if (step.border == 'grid') {
          rowChildren.add(Container(width: 1.4, color: PaperView.ink));
        } else {
          rowChildren.add(SizedBox(width: gapPx));
        }
      }
    }

    const borderSide = BorderSide(color: PaperView.ink, width: 1.4);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: (topBottom || anyInverted) ? 2.0 : 0.0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: topBottom ? borderSide : BorderSide.none,
            bottom: topBottom ? borderSide : BorderSide.none,
            left: framed ? borderSide : BorderSide.none,
            right: framed ? borderSide : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: framed ? 1.4 : 0, vertical: topBottom ? 1.4 : 0),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: rowChildren),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStepWidgets(
    List<PaperStep> stepList, {
    required int cols,
    required double innerWidth,
    required double rowHeight,
    bool parentInverted = false,
  }) {
    final out = <Widget>[];
    for (final step in stepList) {
      switch (step.kind) {
        case 'line':
          out.add(_line(step, parentInverted: parentInverted));
        case 'cols':
          out.add(_columns(step, cols, parentInverted: parentInverted));
        case 'rule':
          if (step.ruleStyle == 'stars') {
            out.add(
              _words(
                List.filled(math.max(4, cols ~/ 2), '*').join(' '),
                _style(const PaperStep(kind: 'line'), inverted: parentInverted),
                const [],
                align: TextAlign.center,
              ),
            );
          } else {
            out.add(
              SizedBox(
                height: rowHeight,
                width: double.infinity,
                child: CustomPaint(
                  painter: _Dashes(
                    letter,
                    style: step.ruleStyle,
                    inkColor: parentInverted ? PaperView.paper : PaperView.ink,
                  ),
                ),
              ),
            );
          }
        case 'feed':
          out.add(SizedBox(height: rowHeight * step.count.clamp(0, 6)));
        case 'barcode' || 'bitmap':
          out.add(_graphic(step, innerWidth, parentInverted: parentInverted));
        case 'grid':
          if (!parentInverted) {
            out.add(_grid(step, cols, innerWidth, rowHeight));
          }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cols = _pageColumns;
    final sheetWidth = cols < PaperView.columns
        ? (cols * letter + 2 * PaperView._margin).clamp(150.0, fullWidth)
        : fullWidth;
    final innerWidth = math.max(80.0, sheetWidth - 2 * PaperView._margin);
    final row = letter / PaperView._advance * 1.25; // the height of one ordinary line
    final rows = _buildStepWidgets(steps, cols: cols, innerWidth: innerWidth, rowHeight: row);
    return Center(
      child: SizedBox(
        width: sheetWidth,
        child: PhysicalShape(
          clipper: const _TornEdge(),
          color: PaperView.paper,
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(PaperView._margin, 14, PaperView._margin, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints a packed 1-bit raster (`1` = black ink, MSB first, rows padded to whole bytes) onto thermal paper.
class _MonoGridPainter extends CustomPainter {
  const _MonoGridPainter({required this.bytes, required this.cols, required this.rows, this.inkColor = PaperView.ink});

  final Uint8List bytes;
  final int cols;
  final int rows;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (cols <= 0 || rows <= 0 || bytes.isEmpty) return;
    final paint = Paint()
      ..color = inkColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;
    final rowBytes = (cols + 7) >> 3;
    final cellW = size.width / cols;
    final cellH = size.height / rows;
    for (var r = 0; r < rows; r++) {
      final rowBase = r * rowBytes;
      if (rowBase >= bytes.length) break;
      var runStart = -1;
      for (var c = 0; c <= cols; c++) {
        var on = false;
        if (c < cols) {
          final bIdx = rowBase + (c >> 3);
          if (bIdx < bytes.length) {
            on = (bytes[bIdx] & (0x80 >> (c & 7))) != 0;
          }
        }
        if (on && runStart < 0) {
          runStart = c;
        } else if (!on && runStart >= 0) {
          canvas.drawRect(Rect.fromLTRB(runStart * cellW, r * cellH, c * cellW + 0.25, (r + 1) * cellH + 0.25), paint);
          runStart = -1;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MonoGridPainter old) =>
      old.cols != cols || old.rows != rows || old.inkColor != inkColor || !listEquals(old.bytes, bytes);
}

/// A printed rule across the paper: dashed, double or solid.
class _Dashes extends CustomPainter {
  const _Dashes(this.letter, {this.style = 'dashed', this.inkColor = PaperView.ink});

  final double letter;
  final String style;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = inkColor
      ..strokeWidth = style == 'solid' ? 1.6 : 1;
    final y = size.height / 2;
    if (style == 'solid') {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), stroke);
      return;
    }
    if (style == 'double') {
      canvas.drawLine(Offset(0, y - 2), Offset(size.width, y - 2), stroke);
      canvas.drawLine(Offset(0, y + 2), Offset(size.width, y + 2), stroke);
      return;
    }
    for (var x = 0.0; x < size.width; x += letter) {
      canvas.drawLine(Offset(x + letter * 0.15, y), Offset(x + letter * 0.85, y), stroke);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.letter != letter || old.style != style || old.inkColor != inkColor;
}

/// The paper's outline: straight at the top and the sides, and the teeth of the printer's cutter along the
/// bottom.
class _TornEdge extends CustomClipper<Path> {
  const _TornEdge();

  static const _tooth = 8.0;
  static const _depth = 5.0;

  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - _depth);
    final teeth = (size.width / _tooth).ceil();
    final each = size.width / teeth;
    for (var n = teeth; n > 0; n--) {
      path
        ..lineTo((n - 0.5) * each, size.height)
        ..lineTo((n - 1) * each, size.height - _depth);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_TornEdge old) => false;
}
