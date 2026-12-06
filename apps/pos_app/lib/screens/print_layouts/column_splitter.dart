part of '../print_layouts_screen.dart';

/// Draggable vertical bar between two adjacent columns of a 2D `grid_row` that adjusts their `flex` weights.
class _ColumnSplitter extends StatefulWidget {
  const _ColumnSplitter({
    super.key,
    required this.leftFlex,
    required this.rightFlex,
    required this.totalFlex,
    required this.availableWidth,
    required this.onResize,
  });

  final int leftFlex;
  final int rightFlex;
  final int totalFlex;
  final double availableWidth;
  final void Function(int leftFlex, int rightFlex) onResize;

  @override
  State<_ColumnSplitter> createState() => _ColumnSplitterState();
}

class _ColumnSplitterState extends State<_ColumnSplitter> {
  int _startLeft = 6;
  int _pairSum = 12;
  double _accumDx = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        setState(() {
          _dragging = true;
          _startLeft = widget.leftFlex;
          _pairSum = (widget.leftFlex + widget.rightFlex).clamp(2, 24);
          _accumDx = 0;
        });
      },
      onHorizontalDragUpdate: (details) {
        _accumDx += details.delta.dx;
        final pxPerFlex = math.max(12.0, widget.availableWidth / math.max(1, widget.totalFlex));
        final delta = (_accumDx / pxPerFlex).round();
        final minF = _pairSum >= 4 ? 2 : 1;
        final nextLeft = (_startLeft + delta).clamp(minF, _pairSum - minF);
        final nextRight = _pairSum - nextLeft;
        if (nextLeft != widget.leftFlex || nextRight != widget.rightFlex) {
          widget.onResize(nextLeft, nextRight);
        }
      },
      onHorizontalDragEnd: (_) => setState(() => _dragging = false),
      onHorizontalDragCancel: () => setState(() => _dragging = false),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: Tooltip(
          message: 'Drag left or right to resize column widths',
          child: SizedBox(
            width: 14,
            height: 76,
            child: Center(
              child: Container(
                width: 4,
                height: 36,
                decoration: BoxDecoration(
                  color: _dragging ? scheme.primary : scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
