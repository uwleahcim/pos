part of '../print_layouts_screen.dart';

/// The row of a box: a frame around elements and side-by-side rows of its own, how much of the paper's
/// width is left inside it, and what can be set for the frame (its outline, its margin and padding, white
/// on black, hidden when empty).
mixin _PrintLayoutsBox
    on
        _PrintLayoutsCore,
        _PrintLayoutsPreview,
        _PrintLayoutsChanges,
        _PrintLayoutsWords,
        _PrintLayoutsAdding,
        _PrintLayoutsInspector,
        _PrintLayoutsDragging,
        _PrintLayoutsGrid {
  int _boxPrintablePct(LayoutProfile profile, LayoutElement boxEl) {
    final dots = profile.paperWidth == '58mm' ? 384 : 576;
    final bw = switch (boxEl.style) {
      'none' => 0,
      'double' => 6,
      'stars' => 10,
      _ => 2,
    };
    final invRim = (boxEl.invert && boxEl.style != 'none') ? 3 : 0;
    final minInner = math.min(64, math.max(24, dots - 2 * (bw + invRim) - 8));
    final effMargin = math.min(boxEl.margin.clamp(0, 96), math.max(0, (dots - minInner - 2 * (bw + invRim)) ~/ 2));
    final boxW = math.max(24, dots - 2 * effMargin);
    final reqPad = math.max(boxEl.invert ? 4 : 0, boxEl.padding.clamp(0, 36));
    final effPad = math.min(reqPad, math.max(0, (boxW - minInner - 2 * (bw + invRim)) ~/ 2));
    final inner = math.max(24, boxW - 2 * (bw + invRim + effPad));
    return ((inner * 100) / dots).round().clamp(10, 100);
  }

  Widget _boxCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement boxEl,
    int index,
    int total,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final boxOpen = _expandedElementId == boxEl.id;
    final boxFocused = _lastFocusedElementId == boxEl.id;
    final pct = _boxPrintablePct(profile, boxEl);
    final showInlineUnbox = boxEl.elements.isNotEmpty && MediaQuery.sizeOf(context).width >= 430;

    LayoutElement? selectedNested;
    for (final sub in boxEl.elements) {
      if (!sub.isGrid && sub.id == _expandedElementId) {
        selectedNested = sub;
        break;
      }
    }

    final visualInset = (boxEl.margin * 0.22).clamp(0.0, 24.0);
    final styleLabel = boxStyleLabels[boxEl.style] ?? boxEl.style;
    final countSuffix = boxEl.elements.isEmpty ? '' : ' (${boxEl.elements.length})';

    return _wrapInsertedAnchor(
      boxEl.id,
      Card(
        key: ValueKey('element:${boxEl.id}'),
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: BorderSide(color: scheme.tertiary.withAlpha(boxFocused ? 185 : 110), width: boxFocused ? 1.6 : 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Bounding box header bar
            InkWell(
              onTap: () => setState(() {
                _lastFocusedElementId = boxEl.id;
                _expandedElementId = boxOpen ? null : boxEl.id;
              }),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(_rowRadius)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, boxEl),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('up:${boxEl.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move box up',
                            onPressed: index > 0 ? () => _moveElement(index, index - 1) : null,
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                        ),
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('down:${boxEl.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move box down',
                            onPressed: index < total - 1 ? () => _moveElement(index, index + 1) : null,
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.crop_din_outlined, size: 19, color: boxEl.enabled ? scheme.tertiary : scheme.outline),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bounding box · $styleLabel$countSuffix',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: boxEl.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            boxEl.enabled
                                ? 'Margin ${boxEl.margin} dots · $pct% printable width${boxEl.invert ? ' · Inverted' : ''}'
                                : 'Hidden',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('box-pick:${boxEl.id}'),
                      tooltip: 'Add or move element into box',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _pickForBox(loaded, profile, boxEl.id),
                      icon: Icon(Icons.add_circle_outline, color: scheme.tertiary),
                    ),
                    if (showInlineUnbox)
                      IconButton(
                        key: ValueKey('box-unbox:${boxEl.id}'),
                        tooltip: 'Unbox (keep elements as normal rows)',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(profile.unboxElement(boxEl.id)),
                        icon: const Icon(Icons.view_agenda_outlined),
                      ),
                    IconButton(
                      key: ValueKey('delete:${boxEl.id}'),
                      tooltip: 'Remove bounding box',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeElement(boxEl.id),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    Icon(Icons.tune_outlined, size: 19, color: boxOpen ? scheme.primary : scheme.onSurfaceVariant),
                    Switch(
                      key: ValueKey('toggle:${boxEl.id}'),
                      value: boxEl.enabled,
                      onChanged: (on) => _updateElement(boxEl.id, (cur) => cur.copyWith(enabled: on)),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),

            // 2. Box interior DragTarget (visually inset by outer margin)
            Padding(
              padding: EdgeInsets.fromLTRB(8 + visualInset, 8, 8 + visualInset, 8),
              child: DragTarget<String>(
                key: ValueKey('box-drop:${boxEl.id}'),
                onWillAcceptWithDetails: (d) {
                  if (d.data == boxEl.id) return false;
                  final cand = profile.findElement(d.data);
                  return cand != null && !cand.isBox;
                },
                onAcceptWithDetails: (d) {
                  final moved = profile.findElement(d.data);
                  if (moved != null) _ensureElementScenario(profile, moved);
                  _updateActiveProfile(profile.putInBox(d.data, boxEl.id), focusElementId: d.data);
                },
                builder: (context, candidates, _) {
                  final hovering = candidates.isNotEmpty;
                  final borderCol = hovering
                      ? scheme.tertiary
                      : boxEl.style == 'none'
                      ? scheme.outlineVariant.withAlpha(110)
                      : scheme.tertiary.withAlpha(150);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: hovering
                          ? scheme.tertiaryContainer.withAlpha(120)
                          : boxEl.invert
                          ? scheme.inverseSurface.withAlpha(28)
                          : scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: borderCol,
                        width: hovering ? 2.0 : (boxEl.style == 'double' ? 2.2 : 1.2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (boxEl.elements.isEmpty)
                          InkWell(
                            onTap: () => _pickForBox(loaded, profile, boxEl.id),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                              child: Text(
                                hovering
                                    ? 'Drop here to place inside bounding box'
                                    : 'Drop fields or 2D rows here, or tap + to group inside this box',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          )
                        else
                          for (final (si, sub) in boxEl.elements.indexed)
                            if (sub.isGrid)
                              _gridRowCard(
                                context,
                                loaded,
                                profile,
                                sub,
                                si,
                                boxEl.elements.length,
                                parentBoxId: boxEl.id,
                              )
                            else
                              _boxElementTile(context, loaded, profile, boxEl, sub, si),
                      ],
                    ),
                  );
                },
              ),
            ),

            // 3. Bounding box outline & margin inspector
            Unfold(
              open: boxOpen,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  Padding(padding: const EdgeInsets.all(12), child: _boxInspector(context, profile, boxEl)),
                ],
              ),
            ),

            // 4. Full-width inspector for whichever nested leaf element inside the box is selected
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
                                          key: ValueKey('insert-below:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.playlist_add_outlined, size: 15),
                                          label: const Text('Add element below'),
                                          onPressed: () => _addElement(afterElementId: selectedNested!.id),
                                        ),
                                        ActionChip(
                                          key: ValueKey('extract:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.open_in_full_outlined, size: 15),
                                          label: const Text('Move out of box'),
                                          onPressed: () => _updateActiveProfile(
                                            profile.moveToFullWidthRow(selectedNested!.id, beforeRowId: boxEl.id),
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

  Widget _boxElementTile(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement boxEl,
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
        padding: EdgeInsets.only(top: subIdx == 0 ? 0 : 4),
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
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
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
                  Icon(_elementIcon(sub), size: 17, color: sub.enabled ? scheme.primary : scheme.outline),
                  const SizedBox(width: 6),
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
                  if (boxEl.elements.length > 1 && subIdx > 0)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('box-up:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        tooltip: 'Move up in box',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInBox(boxEl.id, subIdx, subIdx - 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                    ),
                  if (boxEl.elements.length > 1 && subIdx < boxEl.elements.length - 1)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('box-down:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        tooltip: 'Move down in box',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInBox(boxEl.id, subIdx, subIdx + 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_down),
                      ),
                    ),
                  SizedBox(
                    width: 26,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('toggle:${sub.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 17,
                      tooltip: sub.enabled ? 'Hide element' : 'Show element',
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

  Widget _boxInspector(BuildContext context, LayoutProfile profile, LayoutElement boxEl) {
    final theme = Theme.of(context);
    final pct = _boxPrintablePct(profile, boxEl);
    final showUnboxChip = boxEl.elements.isNotEmpty && MediaQuery.sizeOf(context).width < 430;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showUnboxChip) ...[
          ActionChip(
            key: ValueKey('box-unbox:${boxEl.id}'),
            avatar: const Icon(Icons.view_agenda_outlined, size: 16),
            label: const Text('Unbox (keep elements)'),
            onPressed: () => _updateActiveProfile(profile.unboxElement(boxEl.id)),
          ),
          const SizedBox(height: 10),
        ],
        Text('Outline style', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in boxStyleLabels.entries)
              ChoiceChip(
                key: ValueKey('box-style:${boxEl.id}:$key'),
                label: Text(value),
                selected: boxEl.style == key,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(style: key)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Outer margin: ${boxEl.margin} dots per side ($pct% printable width inside)',
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (m, label) in const [
              (0, 'Flush (0)'),
              (12, 'Small (12)'),
              (24, 'Medium (24)'),
              (48, 'Wide (48)'),
              (72, 'Inset (72)'),
            ])
              ChoiceChip(
                key: ValueKey('box-margin:${boxEl.id}:$m'),
                label: Text(label),
                selected: boxEl.margin == m,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(margin: m)),
              ),
          ],
        ),
        Slider(
          key: ValueKey('box-margin-slider:${boxEl.id}'),
          min: 0,
          max: 96,
          divisions: 24,
          label: '${boxEl.margin} dots',
          value: boxEl.margin.clamp(0, 96).toDouble(),
          onChanged: (v) => _updateElement(boxEl.id, (b) => b.copyWith(margin: v.round())),
        ),
        Text('Inner padding (clearance inside outline)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (p, label) in const [
              (0, 'Tight (0)'),
              (6, 'Compact (6)'),
              (12, 'Normal (12)'),
              (20, 'Roomy (20)'),
              (32, 'Wide (32)'),
            ])
              ChoiceChip(
                key: ValueKey('box-padding:${boxEl.id}:$p'),
                label: Text(label),
                selected: boxEl.padding == p,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(padding: p)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilterChip(
              key: ValueKey('box-invert:${boxEl.id}'),
              label: const Text('White on black'),
              selected: boxEl.invert,
              onSelected: (on) => _updateElement(boxEl.id, (b) => b.copyWith(invert: on)),
            ),
            FilterChip(
              key: ValueKey('box-collapse:${boxEl.id}'),
              label: const Text('Auto-hide when empty'),
              selected: boxEl.collapseEmpty,
              onSelected: (on) => _updateElement(boxEl.id, (b) => b.copyWith(collapseEmpty: on)),
            ),
          ],
        ),
      ],
    );
  }
}
