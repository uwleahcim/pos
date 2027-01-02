part of '../printers_screen.dart';

/// The printers that take a printer's tickets when it is down: the way from one printer to another through
/// their fallbacks, a loop said in words (Save refuses one), and how a fallback is drawn on a card, as a
/// choice to add and as a row to take out.
mixin _PrintersFallbacks on _PrintersCore, _PrintersNames {
  /// The way from [from] along the fallbacks to [to], both ends on it; null when there is none.
  List<_PrinterRow>? _wayTo(_PrinterRow from, _PrinterRow to) {
    final byId = {for (final r in _rows) r.id: r};
    final cameFrom = <_PrinterRow, _PrinterRow?>{from: null};
    final ahead = [from];
    while (ahead.isNotEmpty) {
      final at = ahead.removeAt(0);
      if (at == to) {
        final way = <_PrinterRow>[];
        for (_PrinterRow? step = to; step != null; step = cameFrom[step]) {
          way.insert(0, step);
        }
        return way;
      }
      for (final id in at.fallbacks) {
        final next = byId[id];
        if (next == null || cameFrom.containsKey(next)) continue;
        cameFrom[next] = at;
        ahead.add(next);
      }
    }
    return null;
  }

  /// Why [other] cannot be a fallback of [row]: it falls back to [row] already, itself or through others,
  /// so the two would go round in a loop. Null when it can.
  String? _loopNote(_PrinterRow row, _PrinterRow other) {
    final way = _wayTo(other, row);
    if (way == null) return null;
    if (way.length <= 2) return 'would loop back here';
    final through = [for (final step in way.sublist(1, way.length - 1)) _fallbackName(step)].join(', then ');
    return 'would loop back here through $through';
  }

  /// A loop the fallbacks go round in, said in words; null when there is none.
  String? get _loop {
    for (final row in _rows) {
      for (final id in row.fallbacks) {
        final other = _rows.where((r) => r.id == id).firstOrNull;
        final way = other == null ? null : _wayTo(other, row);
        if (way == null) continue;
        final said = StringBuffer('the ${_title(row)} falls back to the ${_title(way.first)}');
        for (final step in way.skip(1)) {
          said.write(', which falls back to the ${_title(step)}');
        }
        return 'The fallbacks go round in a loop: $said. Take one of them out.';
      }
    }
    return null;
  }

  /// One printer in a card's list of fallbacks to add. One that would make a loop is shown, says why, and
  /// cannot be picked.
  DropdownMenuItem<String> _fallbackChoice(BuildContext context, _PrinterRow row, _PrinterRow other) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loop = _loopNote(row, other);
    return DropdownMenuItem(
      key: ValueKey('fallback-choice:${row.id}:${other.id}'),
      value: other.id,
      enabled: loop == null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _fallbackName(other),
            overflow: TextOverflow.ellipsis,
            style: loop == null ? null : TextStyle(color: scheme.onSurface.withValues(alpha: 0.38)),
          ),
          if (loop != null)
            Text(
              loop,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  /// One fallback: the handle to move it (the order is the order tried, so no number is put before its
  /// name), its name and the bin. One that leads back to this printer (saved before loops were refused, or
  /// made by joining two cards) is marked.
  Widget _fallbackRow(BuildContext context, _PrinterRow row, int j) {
    final id = row.fallbacks[j];
    final other = _rows.where((r) => r.id == id).firstOrNull;
    final scheme = Theme.of(context).colorScheme;
    final loops = other != null && _wayTo(other, row) != null;
    return Row(
      key: ValueKey('fallback:${row.id}:$id'),
      children: [
        ReorderableDragStartListener(
          index: j,
          child: Padding(
            key: ValueKey('fallback-handle:${row.id}:$id'),
            padding: const EdgeInsets.all(10),
            child: Icon(Icons.drag_handle, color: scheme.onSurfaceVariant),
          ),
        ),
        // (its name goes on in a second line: cut on a phone, it lost its address, and that it loops)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              other == null
                  ? '$id (no longer a printer)'
                  : other.stations.isEmpty
                  ? 'New printer'
                  : '${_title(other)} · ${other.address.text}${loops ? ' · loops back here' : ''}',
              style: loops ? TextStyle(color: scheme.error) : null,
            ),
          ),
        ),
        IconButton(
          key: ValueKey('fallback-delete:${row.id}:$id'),
          tooltip: 'Remove this fallback',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => setState(() => row.fallbacks.remove(id)),
        ),
      ],
    );
  }
}
