part of '../print_layouts_screen.dart';

/// The editor's side of the screen: the four papers to pick from (tickets, bills, pack sheets, bag
/// labels), the profile's card, then the layout's rows in the order they print, each one where another
/// can be dropped (over it, under it, or beside it), and Add element.
mixin _PrintLayoutsCanvas
    on
        _PrintLayoutsCore,
        _PrintLayoutsChanges,
        _PrintLayoutsProfiles,
        _PrintLayoutsOrganizer,
        _PrintLayoutsAdding,
        _PrintLayoutsElementCard,
        _PrintLayoutsGrid,
        _PrintLayoutsBox {
  Widget _editorList(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insertHint = _insertionHintFor(loaded, profile, _lastFocusedElementId);

    return ListView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(2400),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        DragTarget<String>(
          key: const ValueKey('drop-top-edge'),
          onWillAcceptWithDetails: (d) => profile.elements.isNotEmpty && d.data != profile.elements.first.id,
          onAcceptWithDetails: (d) => _updateActiveProfile(
            profile.moveToFullWidthRow(d.data, beforeRowId: profile.elements.firstOrNull?.id),
            focusElementId: d.data,
          ),
          builder: (context, candidates, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Dedicated Paper Type tabs (4 intuitive paper families)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (code, icon, label) in const [
                    ('ticket', Icons.restaurant_menu_outlined, 'Kitchen & bar tickets'),
                    ('bill', Icons.receipt_long_outlined, 'Bills & receipts'),
                    ('pack', Icons.checklist_outlined, 'Pack sheets'),
                    ('labels', Icons.label_outline, 'Bag labels'),
                  ])
                    ChoiceChip(
                      key: ValueKey('family:$code'),
                      avatar: Icon(icon, size: 17),
                      label: Text(label),
                      selected: _selectedDocType == code,
                      onSelected: (_) => _selectDocType(code),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              // 2. Structured Default layout + Priority-ordered Overrides + Paper width
              _profileOrganizerCard(context, loaded, profile),
              const SizedBox(height: 14),

              // 3. 2D Grid & elements header + Focus-aware Add element button
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('2D layout grid & fields · ${profile.name}', style: theme.textTheme.titleMedium),
                        Text(
                          'Drag up or down to reorder rows, or drag onto the left or right side of any row to place fields side by side.',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          key: const ValueKey('layout-insert-hint'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.south_east, size: 14, color: scheme.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                insertHint,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('layout-element-add'),
                    onPressed: () => _addElement(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add element'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (candidates.isNotEmpty)
                Container(
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                ),
            ],
          ),
        ),
        for (var idx = 0; idx < profile.elements.length; idx++)
          _canvasRow(context, loaded, profile, profile.elements[idx], idx, profile.elements.length),
        DragTarget<String>(
          key: const ValueKey('drop-bottom-edge'),
          onWillAcceptWithDetails: (d) => profile.elements.isNotEmpty && d.data != profile.elements.last.id,
          onAcceptWithDetails: (d) => _updateActiveProfile(profile.moveToFullWidthRow(d.data), focusElementId: d.data),
          builder: (context, candidates, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: _draggingElementId != null ? 36 : 8,
            alignment: Alignment.center,
            decoration: candidates.isNotEmpty
                ? BoxDecoration(
                    color: scheme.primaryContainer.withAlpha(140),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.primary, width: 1.5),
                  )
                : null,
            child: candidates.isNotEmpty
                ? Text(
                    'Move to bottom full-width row',
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onPrimaryContainer),
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _canvasRow(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    int index,
    int total,
  ) {
    final nextRowId = index + 1 < total ? profile.elements[index + 1].id : null;
    return _CanvasRowDropTarget(
      key: ValueKey('canvas-row:${row.id}'),
      rowId: row.id,
      isGridRow: row.isGrid || row.isBox,
      canSplitSideBySide: !row.isGrid && !row.isBox,
      canDragItemSplit: (draggedId) {
        final d = profile.findElement(draggedId);
        return d != null && !d.isGrid && !d.isBox && !row.isBox && (!row.isGrid || row.cells.length < 4);
      },
      onDropAbove: (draggedId) =>
          _updateActiveProfile(profile.moveToFullWidthRow(draggedId, beforeRowId: row.id), focusElementId: draggedId),
      onDropBelow: (draggedId) => _updateActiveProfile(
        profile.moveToFullWidthRow(draggedId, beforeRowId: nextRowId),
        focusElementId: draggedId,
      ),
      onDropLeftColumn: (draggedId) => _updateActiveProfile(
        profile.placeSideBySide(draggedId, row.id, placeBefore: true),
        focusElementId: draggedId,
      ),
      onDropRightColumn: (draggedId) => _updateActiveProfile(
        profile.placeSideBySide(draggedId, row.id, placeBefore: false),
        focusElementId: draggedId,
      ),
      child: row.isGrid
          ? _gridRowCard(context, loaded, profile, row, index, total)
          : row.isBox
          ? _boxCard(context, loaded, profile, row, index, total)
          : _elementCard(context, loaded, profile, row, index, total),
    );
  }
}
