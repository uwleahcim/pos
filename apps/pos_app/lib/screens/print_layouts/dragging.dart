part of '../print_layouts_screen.dart';

/// Picking a row up: the handle it is dragged by, and what follows the finger.
mixin _PrintLayoutsDragging on _PrintLayoutsCore, _PrintLayoutsWords {
  Widget _dragFeedback(BuildContext context, PrintLayoutsSettings loaded, String docType, LayoutElement el) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = el.isGrid
        ? '${el.cells.length}-column grid row'
        : el.isBox
        ? 'Bounding box'
        : _elementTitle(loaded, docType, el);
    return Transform.translate(
      offset: const Offset(-20, -20),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        color: scheme.surfaceContainerHigh,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_elementIcon(el), size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(
    BuildContext context,
    PrintLayoutsSettings loaded,
    String docType,
    LayoutElement el, {
    bool compact = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Draggable<String>(
      data: el.id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => setState(() {
        _draggingElementId = el.id;
        _lastFocusedElementId = el.id;
      }),
      onDragEnd: (_) => setState(() => _draggingElementId = null),
      onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
      feedback: _dragFeedback(context, loaded, docType, el),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Tooltip(
          message: (el.isGrid || el.isBox)
              ? 'Drag up or down'
              : 'Drag to reorder, drop into a bounding box, or drop beside a row for 2D columns',
          child: Padding(
            key: ValueKey('drag:${el.id}'),
            padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 4, vertical: compact ? 6 : 10),
            child: Icon(Icons.drag_indicator, size: compact ? 17 : 20, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
