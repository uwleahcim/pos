part of '../print_layouts_screen.dart';

/// The row of elements side by side: its columns with the bar between two that sets how wide each is,
/// what is in each column, and what can be set for the row as a whole (its border, how its columns line
/// up, an empty column closed).
mixin _PrintLayoutsGrid
    on
        _PrintLayoutsCore,
        _PrintLayoutsPreview,
        _PrintLayoutsChanges,
        _PrintLayoutsWords,
        _PrintLayoutsAdding,
        _PrintLayoutsInspector,
        _PrintLayoutsDragging {
  Widget _gridRowCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    int index,
    int total, {
    String? parentBoxId,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rowOpen = _expandedElementId == row.id;
    final rowFocused = _lastFocusedElementId == row.id;
    final totalFlex = row.cells.fold<int>(0, (sum, c) => sum + c.flex.clamp(1, 12)).clamp(1, 96);
    final ratios = [for (final c in row.cells) '${((c.flex * 100) / totalFlex).round()}%'].join(' / ');

    LayoutElement? selectedNested;
    for (final c in row.cells) {
      for (final sub in c.elements) {
        if (sub.id == _expandedElementId) {
          selectedNested = sub;
          break;
        }
      }
    }

    final draggedCand = _draggingElementId == null ? null : profile.findElement(_draggingElementId!);
    final draggingLeaf =
        _draggingElementId != null &&
        _draggingElementId != row.id &&
        draggedCand != null &&
        !draggedCand.isGrid &&
        !draggedCand.isBox;

    return _wrapInsertedAnchor(
      row.id,
      Card(
        key: ValueKey('element:${row.id}'),
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: BorderSide(color: scheme.primary.withAlpha(rowFocused ? 170 : 90), width: rowFocused ? 1.4 : 1.0),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Grid row header bar
            InkWell(
              onTap: () => setState(() {
                _lastFocusedElementId = row.id;
                _expandedElementId = rowOpen ? null : row.id;
              }),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(_rowRadius)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, row),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('up:${row.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move grid row up',
                            onPressed: index > 0
                                ? () {
                                    if (parentBoxId != null) {
                                      _updateActiveProfile(
                                        profile.moveInBox(parentBoxId, index, index - 1),
                                        focusElementId: row.id,
                                      );
                                    } else {
                                      _moveElement(index, index - 1);
                                    }
                                  }
                                : null,
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                        ),
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('down:${row.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move grid row down',
                            onPressed: index < total - 1
                                ? () {
                                    if (parentBoxId != null) {
                                      _updateActiveProfile(
                                        profile.moveInBox(parentBoxId, index, index + 1),
                                        focusElementId: row.id,
                                      );
                                    } else {
                                      _moveElement(index, index + 1);
                                    }
                                  }
                                : null,
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.view_column_outlined, size: 19, color: row.enabled ? scheme.primary : scheme.outline),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${row.cells.length}-column 2D row · $ratios',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: row.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            row.enabled
                                ? '${gridBorderLabels[row.border] ?? row.border} · ${gridValignLabels[row.valign] ?? row.valign} align'
                                : 'Hidden',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (parentBoxId != null)
                      IconButton(
                        key: ValueKey('extract:${row.id}'),
                        tooltip: 'Move row out of bounding box',
                        iconSize: 18,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(
                          profile.moveToFullWidthRow(row.id, beforeRowId: parentBoxId),
                          focusElementId: row.id,
                        ),
                        icon: const Icon(Icons.open_in_full_outlined),
                      ),
                    if (row.cells.length < 4)
                      IconButton(
                        key: ValueKey('grid-add-col:${row.id}'),
                        tooltip: 'Add column',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(profile.addGridColumn(row.id), focusElementId: row.id),
                        icon: const Icon(Icons.add_box_outlined),
                      ),
                    IconButton(
                      key: ValueKey('grid-unsplit:${row.id}'),
                      tooltip: 'Unsplit to full-width rows',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _updateActiveProfile(profile.unsplitGridRow(row.id)),
                      icon: const Icon(Icons.view_agenda_outlined),
                    ),
                    // (its columns are always out; this is the sign of its own settings, lit while they are)
                    Icon(Icons.tune_outlined, size: 19, color: rowOpen ? scheme.primary : scheme.onSurfaceVariant),
                    Switch(
                      key: ValueKey('toggle:${row.id}'),
                      value: row.enabled,
                      onChanged: (on) => _updateElement(row.id, (cur) => cur.copyWith(enabled: on)),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),

            // 2. Interactive 2D side-by-side columns + draggable resize splitters
            Padding(
              padding: const EdgeInsets.all(8),
              child: LayoutBuilder(
                builder: (context, box) {
                  final rowWidth = math.max(180.0, box.maxWidth);
                  if (rowWidth < 430) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (ci, cell) in row.cells.indexed) ...[
                          if (ci > 0) const SizedBox(height: 6),
                          _gridCellColumn(context, loaded, profile, row, cell, ci, totalFlex),
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (draggingLeaf && row.cells.length < 4)
                        DragTarget<String>(
                          key: ValueKey('grid-drop-left:${row.id}'),
                          onWillAcceptWithDetails: (d) => d.data != row.id,
                          onAcceptWithDetails: (d) => _updateActiveProfile(
                            profile.placeSideBySide(d.data, row.id, placeBefore: true),
                            focusElementId: d.data,
                          ),
                          builder: (context, cands, _) => Container(
                            width: 28,
                            height: 76,
                            margin: const EdgeInsets.only(right: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cands.isNotEmpty ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cands.isNotEmpty ? scheme.primary : scheme.outlineVariant),
                            ),
                            child: Icon(Icons.add, size: 16, color: scheme.primary),
                          ),
                        ),
                      for (final (ci, cell) in row.cells.indexed) ...[
                        Expanded(
                          flex: cell.flex.clamp(1, 12),
                          child: _gridCellColumn(context, loaded, profile, row, cell, ci, totalFlex),
                        ),
                        if (ci < row.cells.length - 1)
                          _ColumnSplitter(
                            key: ValueKey('grid-splitter:${row.id}:$ci'),
                            leftFlex: cell.flex,
                            rightFlex: row.cells[ci + 1].flex,
                            totalFlex: totalFlex,
                            availableWidth: rowWidth,
                            onResize: (lf, rf) => _updateActiveProfile(
                              profile.resizeGridColumns(row.id, ci, lf, rf),
                              focusElementId: row.id,
                            ),
                          ),
                      ],
                      if (draggingLeaf && row.cells.length < 4)
                        DragTarget<String>(
                          key: ValueKey('grid-drop-right:${row.id}'),
                          onWillAcceptWithDetails: (d) => d.data != row.id,
                          onAcceptWithDetails: (d) => _updateActiveProfile(
                            profile.placeSideBySide(d.data, row.id, placeBefore: false),
                            focusElementId: d.data,
                          ),
                          builder: (context, cands, _) => Container(
                            width: 28,
                            height: 76,
                            margin: const EdgeInsets.only(left: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cands.isNotEmpty ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cands.isNotEmpty ? scheme.primary : scheme.outlineVariant),
                            ),
                            child: Icon(Icons.add, size: 16, color: scheme.primary),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),

            // 3. Grid row style inspector (borders, vertical align, column ratio presets)
            Unfold(
              open: rowOpen,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  Padding(padding: const EdgeInsets.all(12), child: _gridRowInspector(context, profile, row)),
                ],
              ),
            ),

            // 4. Full-width inspector for whichever nested element inside a column is selected
            // (they come out from under the row, and fold back with what was picked last still on them)
            UnfoldLast(
              child: selectedNested == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(height: 1),
                        ColoredBox(
                          color: scheme.surfaceContainerLowest,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_elementIcon(selectedNested), size: 18, color: scheme.primary),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _elementTitle(loaded, profile.docType, selectedNested),
                                            style: theme.textTheme.titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        ActionChip(
                                          key: ValueKey('extract:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.open_in_full_outlined, size: 15),
                                          label: const Text('Full-width row'),
                                          onPressed: () => _updateActiveProfile(
                                            profile.moveToFullWidthRow(
                                              selectedNested!.id,
                                              beforeRowId: parentBoxId ?? row.id,
                                            ),
                                            focusElementId: selectedNested.id,
                                          ),
                                        ),
                                        if (!selectedNested.isField)
                                          ActionChip(
                                            key: ValueKey('delete:${selectedNested.id}'),
                                            visualDensity: VisualDensity.compact,
                                            avatar: const Icon(Icons.delete_outline, size: 15),
                                            label: const Text('Remove'),
                                            onPressed: () => _removeElement(selectedNested!.id),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _elementInspector(context, loaded, profile, selectedNested),
                              ],
                            ),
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

  Widget _gridCellColumn(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    LayoutGridCell cell,
    int colIndex,
    int totalFlex,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pct = ((cell.flex * 100) / totalFlex).round();

    return DragTarget<String>(
      key: ValueKey('grid-cell:${row.id}:${cell.id}'),
      onWillAcceptWithDetails: (d) {
        final item = profile.findElement(d.data);
        return item != null && !item.isGrid && !item.isBox;
      },
      onAcceptWithDetails: (d) {
        final moved = profile.findElement(d.data);
        if (moved != null) _ensureElementScenario(profile, moved);
        _updateActiveProfile(profile.stackInCell(d.data, row.id, cell.id), focusElementId: d.data);
      },
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: hovering
                ? scheme.primaryContainer.withAlpha(140)
                : cell.invert
                ? scheme.inverseSurface.withAlpha(30)
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: hovering ? scheme.primary : scheme.outlineVariant, width: hovering ? 1.8 : 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Column header: width %, invert badge toggle, + add/move, remove column
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Col ${colIndex + 1} · $pct%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('cell-invert:${row.id}:${cell.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 15,
                      tooltip: cell.invert ? 'Normal paper column' : 'White on black badge column',
                      onPressed: () => _updateElement(
                        row.id,
                        (g) => g.copyWith(
                          cells: [for (final c in g.cells) c.id == cell.id ? c.copyWith(invert: !c.invert) : c],
                        ),
                      ),
                      icon: Icon(
                        cell.invert ? Icons.contrast : Icons.invert_colors_outlined,
                        color: cell.invert ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('cell-pick:${row.id}:${cell.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      tooltip: 'Add or move field into this column',
                      onPressed: () => _pickForColumn(loaded, profile, row.id, cell.id),
                      icon: Icon(Icons.add_circle_outline, color: scheme.primary),
                    ),
                  ),
                  if (row.cells.length > 2 || cell.elements.isEmpty)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('cell-remove:${row.id}:${cell.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 15,
                        tooltip: 'Remove column',
                        onPressed: () => _updateActiveProfile(profile.removeGridColumn(row.id, cell.id)),
                        icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              if (cell.elements.isEmpty)
                InkWell(
                  onTap: () => _pickForColumn(loaded, profile, row.id, cell.id),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                    alignment: Alignment.center,
                    child: Text(
                      hovering ? 'Drop here' : 'Drop field or tap +',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (final (si, sub) in cell.elements.indexed)
                  _cellElementTile(context, loaded, profile, row, cell, sub, si),
            ],
          ),
        );
      },
    );
  }

  Widget _cellElementTile(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    LayoutGridCell cell,
    LayoutElement sub,
    int subIdx,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = _expandedElementId == sub.id;
    final focused = _lastFocusedElementId == sub.id;

    return _wrapInsertedAnchor(
      sub.id,
      Padding(
        key: ValueKey('element:${sub.id}'),
        padding: const EdgeInsets.only(top: 4),
        child: Material(
          color: selected ? scheme.secondaryContainer : scheme.surface,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() {
              final opening = !selected;
              _lastFocusedElementId = sub.id;
              _expandedElementId = opening ? sub.id : null;
              if (opening) _ensureElementScenario(profile, sub);
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: selected
                      ? scheme.primary
                      : focused
                      ? scheme.primary.withAlpha(150)
                      : scheme.outlineVariant.withAlpha(140),
                ),
              ),
              child: Row(
                children: [
                  _dragHandle(context, loaded, profile.docType, sub, compact: true),
                  Expanded(
                    child: LongPressDraggable<String>(
                      data: sub.id,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      onDragStarted: () => setState(() {
                        _draggingElementId = sub.id;
                        _lastFocusedElementId = sub.id;
                      }),
                      onDragEnd: (_) => setState(() => _draggingElementId = null),
                      onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
                      feedback: _dragFeedback(context, loaded, profile.docType, sub),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _elementTitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: sub.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            _elementSubtitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (cell.elements.length > 1 && subIdx > 0)
                    SizedBox(
                      width: 20,
                      height: 22,
                      child: IconButton(
                        key: ValueKey('cell-up:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 15,
                        tooltip: 'Move up in column',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInCell(row.id, cell.id, subIdx, subIdx - 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                    ),
                  SizedBox(
                    width: 26,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('toggle:${sub.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 17,
                      tooltip: sub.enabled ? 'Hide field' : 'Show field',
                      onPressed: () {
                        final nextOn = !sub.enabled;
                        if (nextOn) _ensureElementScenario(profile, sub);
                        _updateElement(sub.id, (c) => c.copyWith(enabled: nextOn));
                      },
                      icon: Icon(
                        sub.enabled ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        color: sub.enabled ? scheme.primary : scheme.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridRowInspector(BuildContext context, LayoutProfile profile, LayoutElement row) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Column widths (or drag the vertical bar between columns)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (row.cells.length == 2) ...[
              for (final (key, label, flexes) in const [
                ('3-9', '25% / 75%', [3, 9]),
                ('4-8', '33% / 67%', [4, 8]),
                ('6-6', '50% / 50%', [6, 6]),
                ('8-4', '67% / 33%', [8, 4]),
                ('9-3', '75% / 25%', [9, 3]),
              ])
                ChoiceChip(
                  key: ValueKey('grid-ratio:${row.id}:$key'),
                  label: Text(label),
                  selected: row.cells[0].flex == flexes[0] && row.cells[1].flex == flexes[1],
                  onSelected: (_) =>
                      _updateActiveProfile(profile.applyGridFlexPreset(row.id, flexes), focusElementId: row.id),
                ),
            ] else
              ActionChip(
                key: ValueKey('grid-ratio:${row.id}:equal'),
                label: const Text('Equal column widths'),
                onPressed: () =>
                    _updateActiveProfile(profile.applyGridFlexPreset(row.id, const []), focusElementId: row.id),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Grid border', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in gridBorderLabels.entries)
              ChoiceChip(
                key: ValueKey('grid-border:${row.id}:$key'),
                label: Text(value),
                selected: row.border == key,
                onSelected: (_) => _updateElement(row.id, (g) => g.copyWith(border: key)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Vertical alignment & empty columns', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in gridValignLabels.entries)
              ChoiceChip(
                key: ValueKey('grid-valign:${row.id}:$key'),
                label: Text(value),
                selected: row.valign == key,
                onSelected: (_) => _updateElement(row.id, (g) => g.copyWith(valign: key)),
              ),
            FilterChip(
              key: ValueKey('grid-collapse:${row.id}'),
              label: const Text('Auto-collapse empty columns'),
              selected: row.collapseEmpty,
              onSelected: (on) => _updateElement(row.id, (g) => g.copyWith(collapseEmpty: on)),
            ),
          ],
        ),
      ],
    );
  }
}
