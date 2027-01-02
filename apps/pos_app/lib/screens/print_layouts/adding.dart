part of '../print_layouts_screen.dart';

/// Adding to a layout: what a new element of each kind starts as, where it goes (under the row last
/// worked on, into a column, into a box), the row scrolled to once it is in, two rows put side by side,
/// and a logo made for it.
mixin _PrintLayoutsAdding on _PrintLayoutsCore, _PrintLayoutsPreview, _PrintLayoutsChanges, _PrintLayoutsWords {
  final GlobalKey _insertedAnchorKey = GlobalKey();

  Future<LayoutElement?> _buildNewElement(LayoutProfile profile, String kind) async {
    final actualKind = kind == 'barcode_delivery' ? 'barcode_2d' : kind;
    final uid = '$actualKind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    if (kind == 'grid_row') {
      return LayoutElement(
        id: uid,
        kind: 'grid_row',
        cells: [
          LayoutGridCell(id: '$uid-c1', flex: 6),
          LayoutGridCell(id: '$uid-c2', flex: 6),
        ],
      );
    }
    if (kind == 'box') {
      return LayoutElement(id: uid, kind: 'box', style: 'solid', margin: 12, padding: 12);
    }
    if (kind == 'logo') {
      var logo = _logos.firstOrNull;
      if (logo == null) {
        logo = await _openLogoCreator();
        if (logo == null || !mounted) return null;
      }
      return LayoutElement(id: uid, kind: 'logo', logoId: logo.id, size: 'medium', align: 'center');
    }
    if (kind == 'barcode_delivery' ||
        (kind == 'barcode_2d' && (profile.match.orderTypes.contains('delivery') || _scenario == 'delivery'))) {
      if (profile.docType == 'ticket' || profile.docType == 'bill') {
        _scenario = 'delivery';
      }
      return LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: '{maps_url}',
        caption: 'Directions: {address}',
        size: 'medium',
        align: 'center',
      );
    }
    if (kind == 'barcode_2d') {
      final defaultData = profile.docType == 'bill' ? 'https://pay.pos.local/{order_id}?due={due}' : 'ORD:{order_id}';
      final defaultCap = profile.docType == 'bill' ? 'Scan for order {short_id}' : 'Order #{order_no}';
      return LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: defaultData,
        caption: defaultCap,
        size: 'medium',
        align: 'center',
      );
    }
    if (kind == 'custom_text') {
      return LayoutElement(
        id: uid,
        kind: 'custom_text',
        text: profile.docType == 'bill' ? 'Follow us @goldendragon' : '*** CHECK ALLERGIES ***',
        size: 'normal',
        bold: profile.docType != 'bill',
        align: 'center',
      );
    }
    if (kind == 'tip_guide') {
      return LayoutElement(
        id: uid,
        kind: 'tip_guide',
        percents: const [18, 20, 25],
        tipBase: 'before_tax',
        tipLine: true,
        signatureLine: false,
        size: 'normal',
        align: 'center',
      );
    }
    if (kind == 'divider') {
      return LayoutElement(id: uid, kind: 'divider', style: 'dashed');
    }
    return LayoutElement(id: uid, kind: 'spacer', lines: 1);
  }

  String _insertionHintFor(PrintLayoutsSettings loaded, LayoutProfile profile, String? focusId) {
    if (focusId != null) {
      final topIdx = profile.elements.indexWhere((e) => e.id == focusId);
      if (topIdx >= 0) {
        final el = profile.elements[topIdx];
        final label = el.isGrid
            ? '${el.cells.length}-column 2D row'
            : el.isBox
            ? 'Bounding box'
            : _elementTitle(loaded, profile.docType, el);
        return 'Inserts below "$label"';
      }
      for (final el in profile.elements) {
        if (el.isBox) {
          final subIdx = el.elements.indexWhere(
            (s) => s.id == focusId || (s.isGrid && s.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))),
          );
          if (subIdx >= 0) {
            final sub = el.elements[subIdx];
            final label = sub.isGrid
                ? '${sub.cells.length}-column 2D row'
                : _elementTitle(loaded, profile.docType, sub);
            return 'Inserts inside bounding box below "$label"';
          }
        } else if (el.isGrid) {
          for (final c in el.cells) {
            for (final leaf in c.elements) {
              if (leaf.id == focusId) {
                return 'Inserts below row containing "${_elementTitle(loaded, profile.docType, leaf)}"';
              }
            }
          }
        }
      }
    }
    return 'Inserts at top of paper · Tap any item first to insert below it';
  }

  LayoutProfile _insertElementAtFocus(LayoutProfile profile, LayoutElement added, String? focusId) {
    if (focusId != null) {
      final topIdx = profile.elements.indexWhere((e) => e.id == focusId);
      if (topIdx >= 0) {
        final next = [...profile.elements]..insert(topIdx + 1, added);
        return profile.copyWith(elements: next);
      }
      for (final (idx, el) in profile.elements.indexed) {
        if (el.isBox) {
          final subIdx = el.elements.indexWhere(
            (s) => s.id == focusId || (s.isGrid && s.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))),
          );
          if (subIdx >= 0) {
            if (added.isBox) {
              final next = [...profile.elements]..insert(idx + 1, added);
              return profile.copyWith(elements: next);
            }
            final nextBoxItems = [...el.elements]..insert(subIdx + 1, added);
            final next = [...profile.elements]..[idx] = el.copyWith(elements: nextBoxItems);
            return profile.copyWith(elements: next);
          }
        } else if (el.isGrid) {
          if (el.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))) {
            final next = [...profile.elements]..insert(idx + 1, added);
            return profile.copyWith(elements: next);
          }
        }
      }
    }
    return profile.copyWith(elements: [added, ...profile.elements]);
  }

  void _scrollInsertedIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _insertedAnchorKey.currentContext;
      if (ctx == null) return;
      final list = Scrollable.of(ctx).context.findRenderObject();
      final over = (ctx.findRenderObject()! as RenderBox).localToGlobal(Offset.zero, ancestor: list).dy < 0;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignmentPolicy: over
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  /// What is moved out of its box or its row of columns stands over that from now on, whose head may be far over the
  /// top of the screen: the list goes there with it.
  void _moveOut(LayoutProfile profile, String elementId, {required String from}) {
    setState(() => _justInsertedElementId = elementId);
    _updateActiveProfile(profile.moveToFullWidthRow(elementId, beforeRowId: from), focusElementId: elementId);
    _scrollInsertedIntoView();
  }

  Widget _wrapInsertedAnchor(String elementId, Widget child) {
    if (_justInsertedElementId != elementId) return child;
    return KeyedSubtree(key: _insertedAnchorKey, child: child);
  }

  Future<void> _addElement({String? afterElementId}) async {
    final profile = _activeProfile;
    final loaded = _loaded;
    if (profile == null || loaded == null) return;
    final targetFocusId = afterElementId ?? _lastFocusedElementId;
    final hint = _insertionHintFor(loaded, profile, targetFocusId);
    final kind = await showDialog<String>(
      context: context,
      builder: (_) => AddLayoutElementDialog(docType: profile.docType, insertionHint: hint),
    );
    if (kind == null || !mounted) return;
    final curProfile = _activeProfile ?? profile;
    final added = await _buildNewElement(curProfile, kind);
    if (added == null || !mounted) return;

    final updated = _insertElementAtFocus(_activeProfile ?? curProfile, added, targetFocusId);
    setState(() {
      _expandedElementId = added.id;
      _justInsertedElementId = added.id;
    });
    _updateActiveProfile(updated, focusElementId: added.id);
    _scrollInsertedIntoView();
  }

  void _splitElementSideBySide(LayoutProfile profile, String elementId) {
    final idx = profile.elements.indexWhere((e) => e.id == elementId);
    if (idx < 0 || profile.elements[idx].isGrid || profile.elements[idx].isBox) return;
    // Pair with the next non-grid, non-box element below (or above if at the very end).
    LayoutElement? neighbor;
    var neighborAfter = true;
    for (var i = idx + 1; i < profile.elements.length; i++) {
      if (!profile.elements[i].isGrid && !profile.elements[i].isBox) {
        neighbor = profile.elements[i];
        neighborAfter = true;
        break;
      }
    }
    if (neighbor == null) {
      for (var i = idx - 1; i >= 0; i--) {
        if (!profile.elements[i].isGrid && !profile.elements[i].isBox) {
          neighbor = profile.elements[i];
          neighborAfter = false;
          break;
        }
      }
    }
    if (neighbor != null) {
      final next = neighborAfter
          ? profile.placeSideBySide(neighbor.id, elementId, placeBefore: false)
          : profile.placeSideBySide(elementId, neighbor.id, placeBefore: false);
      _updateActiveProfile(next, focusElementId: elementId);
    } else {
      final uid = 'grid-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      final row = LayoutElement(
        id: uid,
        kind: 'grid_row',
        cells: [
          LayoutGridCell(id: '$uid-c1', flex: 6, elements: [profile.elements[idx]]),
          LayoutGridCell(id: '$uid-c2', flex: 6),
        ],
      );
      final list = [...profile.elements]..[idx] = row;
      setState(() => _expandedElementId = row.id);
      _updateActiveProfile(profile.copyWith(elements: list), focusElementId: row.id);
    }
  }

  List<LayoutElement> _collectMovableLeaves(List<LayoutElement> list, {String? excludeCellId}) {
    final out = <LayoutElement>[];
    for (final el in list) {
      if (el.isBox) {
        out.addAll(_collectMovableLeaves(el.elements, excludeCellId: excludeCellId));
      } else if (el.isGrid) {
        for (final c in el.cells) {
          if (c.id != excludeCellId) {
            out.addAll(_collectMovableLeaves(c.elements, excludeCellId: excludeCellId));
          }
        }
      } else {
        out.add(el);
      }
    }
    return out;
  }

  Future<void> _pickForColumn(PrintLayoutsSettings loaded, LayoutProfile profile, String gridId, String cellId) async {
    final movable = _collectMovableLeaves(profile.elements, excludeCellId: cellId);
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => PickColumnElementDialog(
        movableElements: movable,
        titleOf: (el) => _elementTitle(loaded, profile.docType, el),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.startsWith('move:')) {
      final targetId = choice.substring(5);
      final movedEl = profile.findElement(targetId);
      if (movedEl != null) _ensureElementScenario(profile, movedEl);
      _updateActiveProfile(profile.stackInCell(targetId, gridId, cellId), focusElementId: targetId);
    } else if (choice.startsWith('new:')) {
      final kind = choice.substring(4);
      final created = await _buildNewElement(profile, kind);
      if (created == null || !mounted) return;
      final next = profile.updateElementById(gridId, (grid) {
        return grid.copyWith(
          cells: [
            for (final c in grid.cells) c.id == cellId ? c.copyWith(elements: [...c.elements, created]) : c,
          ],
        );
      });
      setState(() {
        _expandedElementId = created.id;
        _justInsertedElementId = created.id;
      });
      _updateActiveProfile(next, focusElementId: created.id);
      _scrollInsertedIntoView();
    }
  }

  Future<void> _pickForBox(PrintLayoutsSettings loaded, LayoutProfile profile, String boxId) async {
    final movable = <LayoutElement>[];
    for (final el in profile.elements) {
      if (el.id == boxId) continue;
      if (el.isBox) {
        for (final sub in el.elements) {
          if (!sub.isBox) movable.add(sub);
        }
      } else {
        movable.add(el);
        if (el.isGrid) {
          for (final c in el.cells) {
            for (final sub in c.elements) {
              if (!sub.isBox) movable.add(sub);
            }
          }
        }
      }
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => PickColumnElementDialog(
        movableElements: movable,
        dialogTitle: 'Place in bounding box',
        newSectionLabel: 'New element inside this box',
        moveSectionLabel: 'Move an existing field or row into this box',
        allowGridRow: true,
        titleOf: (el) {
          if (el.isGrid) {
            final names = [
              for (final c in el.cells)
                for (final s in c.elements) _elementTitle(loaded, profile.docType, s),
            ];
            return names.isEmpty ? '${el.cells.length}-column 2D row' : '2D row: ${names.join(' · ')}';
          }
          return _elementTitle(loaded, profile.docType, el);
        },
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.startsWith('move:')) {
      final targetId = choice.substring(5);
      final movedEl = profile.findElement(targetId);
      if (movedEl != null) _ensureElementScenario(profile, movedEl);
      _updateActiveProfile(profile.putInBox(targetId, boxId), focusElementId: targetId);
    } else if (choice.startsWith('new:')) {
      final kind = choice.substring(4);
      final created = await _buildNewElement(profile, kind);
      if (created == null || !mounted) return;
      final next = profile.updateElementById(boxId, (box) => box.copyWith(elements: [...box.elements, created]));
      setState(() {
        _expandedElementId = created.id;
        _justInsertedElementId = created.id;
      });
      _updateActiveProfile(next, focusElementId: created.id);
      _scrollInsertedIntoView();
    }
  }

  Future<LayoutLogo?> _openLogoCreator() async {
    final created = await showDialog<LayoutLogo>(
      context: context,
      builder: (_) => LogoCreatorDialog(api: widget.api, token: widget.token),
    );
    if (created == null || !mounted) return null;
    setState(() => _logos = [..._logos, created]);
    return created;
  }
}
