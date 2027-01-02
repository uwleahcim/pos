part of '../print_layouts_screen.dart';

/// The row of one element that stands by itself on the paper: what it is, whether it prints, and, when
/// it is the one worked on, its inspector.
mixin _PrintLayoutsElementCard
    on
        _PrintLayoutsCore,
        _PrintLayoutsPreview,
        _PrintLayoutsChanges,
        _PrintLayoutsWords,
        _PrintLayoutsAdding,
        _PrintLayoutsInspector,
        _PrintLayoutsDragging {
  Widget _elementCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement el,
    int index,
    int total,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final open = _expandedElementId == el.id;
    final focused = _lastFocusedElementId == el.id;
    final showInlineSplit = _besideTheName(context);

    return _wrapInsertedAnchor(
      el.id,
      Card(
        key: ValueKey('element:${el.id}'),
        margin: const EdgeInsets.only(bottom: 6),
        // (the ring of the row worked on is drawn on the card's own edge: the card is no other shape for it)
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: focused
              ? BorderSide(color: scheme.primary.withAlpha(open ? 180 : 120), width: open ? 1.4 : 1.1)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() {
                final opening = !open;
                _lastFocusedElementId = el.id;
                _expandedElementId = opening ? el.id : null;
                if (opening) _ensureElementScenario(profile, el);
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, el),
                    KeepsItsTaps(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 22,
                            child: IconButton(
                              key: ValueKey('up:${el.id}'),
                              padding: EdgeInsets.zero,
                              iconSize: 17,
                              tooltip: 'Move up',
                              onPressed: index > 0 ? () => _moveElement(index, index - 1) : null,
                              icon: const Icon(Icons.keyboard_arrow_up),
                            ),
                          ),
                          SizedBox(
                            width: 24,
                            height: 22,
                            child: IconButton(
                              key: ValueKey('down:${el.id}'),
                              padding: EdgeInsets.zero,
                              iconSize: 17,
                              tooltip: 'Move down',
                              onPressed: index < total - 1 ? () => _moveElement(index, index + 1) : null,
                              icon: const Icon(Icons.keyboard_arrow_down),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: LongPressDraggable<String>(
                        data: el.id,
                        dragAnchorStrategy: pointerDragAnchorStrategy,
                        onDragStarted: () => setState(() {
                          _draggingElementId = el.id;
                          _lastFocusedElementId = el.id;
                        }),
                        onDragEnd: (_) => setState(() => _draggingElementId = null),
                        onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
                        feedback: _dragFeedback(context, loaded, profile.docType, el),
                        child: Row(
                          children: [
                            Icon(_elementIcon(el), size: 20, color: el.enabled ? scheme.primary : scheme.outline),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _elementTitle(loaded, profile.docType, el),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: el.enabled ? null : scheme.outline,
                                    ),
                                  ),
                                  Text(
                                    _elementSubtitle(loaded, profile.docType, el),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showInlineSplit)
                      IconButton(
                        key: ValueKey('split:${el.id}'),
                        tooltip: 'Place side by side (2D columns)',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _splitElementSideBySide(profile, el.id),
                        icon: const Icon(Icons.view_column_outlined),
                      ),
                    if (!el.isField)
                      IconButton(
                        key: ValueKey('delete:${el.id}'),
                        tooltip: 'Remove element',
                        iconSize: 20,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _removeElement(el.id),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    FoldArrow(out: open, size: 20, color: scheme.onSurfaceVariant),
                    Switch(
                      key: ValueKey('toggle:${el.id}'),
                      value: el.enabled,
                      onChanged: (on) {
                        if (on) _ensureElementScenario(profile, el);
                        _updateElement(el.id, (cur) => cur.copyWith(enabled: on));
                      },
                    ),
                  ],
                ),
              ),
            ),
            // its settings come out from under its line, and go back the way they came (docs/motion.md)
            Unfold(
              open: open,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (!showInlineSplit)
                              ActionChip(
                                key: ValueKey('split:${el.id}'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.view_column_outlined, size: 16),
                                label: const Text('Split side by side'),
                                onPressed: () => _splitElementSideBySide(profile, el.id),
                              ),
                            ActionChip(
                              key: ValueKey('insert-below:${el.id}'),
                              visualDensity: VisualDensity.compact,
                              avatar: const Icon(Icons.playlist_add_outlined, size: 16),
                              label: const Text('Add element below'),
                              onPressed: () => _addElement(afterElementId: el.id),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _elementInspector(context, loaded, profile, el),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
