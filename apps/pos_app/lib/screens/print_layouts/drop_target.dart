part of '../print_layouts_screen.dart';

enum _HoverZone { above, below, leftColumn, rightColumn }

/// Wraps a canvas row in a 2D [DragTarget]: dragging along the left handle gutter or top/bottom edges
/// reorders rows vertically, while dragging onto the left or right half of a row splits it into side-by-side
/// 2D columns.
class _CanvasRowDropTarget extends StatefulWidget {
  const _CanvasRowDropTarget({
    super.key,
    required this.rowId,
    required this.isGridRow,
    required this.canSplitSideBySide,
    required this.canDragItemSplit,
    required this.onDropAbove,
    required this.onDropBelow,
    required this.onDropLeftColumn,
    required this.onDropRightColumn,
    required this.child,
  });

  final String rowId;
  final bool isGridRow;
  final bool canSplitSideBySide;
  final bool Function(String draggedId) canDragItemSplit;
  final ValueChanged<String> onDropAbove;
  final ValueChanged<String> onDropBelow;
  final ValueChanged<String> onDropLeftColumn;
  final ValueChanged<String> onDropRightColumn;
  final Widget child;

  @override
  State<_CanvasRowDropTarget> createState() => _CanvasRowDropTargetState();
}

class _CanvasRowDropTargetState extends State<_CanvasRowDropTarget> {
  _HoverZone? _zone;

  _HoverZone _resolveZone(Offset globalOffset, String draggedId) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _HoverZone.above;
    final local = box.globalToLocal(globalOffset);
    final w = box.size.width;
    final h = box.size.height;
    final canSplit = widget.canSplitSideBySide && !widget.isGridRow && widget.canDragItemSplit(draggedId);
    if (!canSplit || local.dx < 72 || local.dy < h * 0.22 || local.dy > h * 0.78) {
      return local.dy < h * 0.5 ? _HoverZone.above : _HoverZone.below;
    }
    final midX = 72 + (w - 72) * 0.5;
    return local.dx < midX ? _HoverZone.leftColumn : _HoverZone.rightColumn;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != widget.rowId,
      onMove: (d) {
        final next = _resolveZone(d.offset, d.data);
        if (_zone != next) setState(() => _zone = next);
      },
      onLeave: (_) {
        if (_zone != null) setState(() => _zone = null);
      },
      onAcceptWithDetails: (d) {
        final target = _resolveZone(d.offset, d.data);
        setState(() => _zone = null);
        switch (target) {
          case _HoverZone.above:
            widget.onDropAbove(d.data);
          case _HoverZone.below:
            widget.onDropBelow(d.data);
          case _HoverZone.leftColumn:
            widget.onDropLeftColumn(d.data);
          case _HoverZone.rightColumn:
            widget.onDropRightColumn(d.data);
        }
      },
      builder: (context, candidates, _) {
        final active = candidates.isNotEmpty ? _zone : null;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            widget.child,
            if (active == _HoverZone.above)
              Positioned(
                top: -2,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            if (active == _HoverZone.below)
              Positioned(
                bottom: 2,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            if (active == _HoverZone.leftColumn || active == _HoverZone.rightColumn)
              Positioned.fill(
                bottom: 6,
                child: IgnorePointer(
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: active == _HoverZone.leftColumn
                                ? scheme.primaryContainer.withAlpha(190)
                                : Colors.transparent,
                            borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                            border: active == _HoverZone.leftColumn
                                ? Border.all(color: scheme.primary, width: 2)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: active == _HoverZone.leftColumn
                              ? Text(
                                  'Left column',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: active == _HoverZone.rightColumn
                                ? scheme.primaryContainer.withAlpha(190)
                                : Colors.transparent,
                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(12)),
                            border: active == _HoverZone.rightColumn
                                ? Border.all(color: scheme.primary, width: 2)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: active == _HoverZone.rightColumn
                              ? Text(
                                  'Right column',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
