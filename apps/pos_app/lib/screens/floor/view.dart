part of '../floor_view.dart';

/// What the floor view draws: the bar of rooms with "Mine" and the count of tables that need a look, the
/// map on its dotted ground (with the person's own tables beside it where there is room), and the legend
/// under it where the screen has the height for one.
mixin _FloorBuild on _FloorCore, _FloorClock, _FloorReading, _FloorRooms, _FloorAttention, _FloorMap {
  @override
  Widget build(BuildContext context) {
    final outbox = widget.outbox;
    final (movedTo, merged) = outbox == null ? (const <String, String>{}, const <String>{}) : queuedTables(outbox);
    final plan = outbox == null
        ? _plan
        : _plan?.withChecks(queuedChecks(outbox)).withServers(queuedServers(outbox)).withTables(movedTo, merged);
    if (plan == null) {
      final failed = _notRead;
      if (failed == null) return const Center(child: ExpressiveLoadingIndicator());
      return NotRead.because(
        failed,
        key: const ValueKey('floor-away'),
        onAgain: () {
          setState(() => _notRead = null); // reading again, and it shows
          unawaited(refresh());
        },
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final rooms = plan.rooms;
    final room = rooms.where((r) => r.id == _room).firstOrNull;
    final growth = _growthFor(plan.tables, room?.id);
    final busy = plan.status.length;
    // "Mine": the tables with a check of the person at this screen. While it is on the other servers' busy
    // tables fade; a free table never does, since anyone may seat it.
    final me = widget.me;
    final mine = me == null ? const <String>{} : tablesOf(plan, me);
    final mineOn = widget.mine && me != null;
    bool faded(String tableId) => mineOn && !mine.contains(tableId) && plan.checksAt(tableId).isNotEmpty;
    final looked = mineOn ? mine : null; // whose tables the count of those needing a look is of
    return Column(
      children: [
        Container(
          height: 54,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              // Pinned at the start, so it is there whichever room is shown and however far the rooms are
              // scrolled.
              if (me != null) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: FilterChip(
                    key: const ValueKey('mine-chip'),
                    label: Text('Mine ${mine.length}'),
                    showCheckmark: false,
                    selected: mineOn,
                    tooltip: mineOn ? 'Show every table the same' : 'Pick out my tables',
                    onSelected: widget.onMine,
                  ),
                ),
                Container(width: 1, height: 26, margin: const EdgeInsets.only(left: 10), color: scheme.outlineVariant),
              ],
              Expanded(
                // Every room's name is there, the ones off the side of the screen too: a room opened by a
                // tap on the map has its name brought into sight.
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      for (final r in [null, ...rooms])
                        Padding(
                          key: _roomChips.putIfAbsent(r?.id, GlobalKey.new),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          child: ChoiceChip(
                            label: Text(r?.name ?? 'Whole floor'),
                            selected: _room == r?.id,
                            onSelected: (_) => _show(r?.id),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: busy > 0 ? posColors.firedBorder : scheme.outline,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '$busy of ${plan.tables.length} tables open',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontFeatures: PosTheme.tabular,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // How many tables need a look, pinned at the end of the bar: seen whichever room is shown and
              // however far the rooms are scrolled; it takes no room while every table is fine.
              if (plan.timers.enabled)
                _Ticking<(int, int)>(
                  clock: _clock,
                  read: (now) => _needingALook(plan, now, only: looked),
                  builder: (context, counts) => _AttentionPill(
                    late: counts.$1,
                    soon: counts.$2,
                    onTap: () => _showAttention(plan, only: looked),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          // The map, and beside it on a screen with the room (a tablet on its side, a Mac) the person's
          // tables as a list while "Mine" is on. Narrower, the map keeps the whole width.
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: posColors.floorCanvas,
                    child: CustomPaint(
                      painter: _FloorGridPainter(color: posColors.floorGridDot),
                      // (the mouse's wheel makes the map larger and smaller: it moves no list beside it)
                      child: TakesTheWheel(
                        child: InteractiveViewer(
                          maxScale: 4,
                          transformationController: _zoom,
                          // The tables are laid out for the room the map has, in points of the screen: what
                          // is written on them is the size it says it is, on a phone as on a Mac.
                          child: LayoutBuilder(
                            // (with the list of my tables beside it, the screen's buttons float over the list)
                            builder: (context, map) => _map(
                              context,
                              plan,
                              growth,
                              map.biggest,
                              faded,
                              listed: mineOn && box.maxWidth >= _MyTables.fitsFrom,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (mineOn && box.maxWidth >= _MyTables.fitsFrom)
                  _MyTables(
                    plan: plan,
                    me: me,
                    tables: [
                      for (final table in plan.tables)
                        if (mine.contains(table.id)) table,
                    ],
                    clock: _clock,
                    onTable: (table) => widget.onTable(plan, table),
                    onHeld: widget.onTableHeld == null ? null : (table) => widget.onTableHeld!(plan, table),
                  ),
              ],
            ),
          ),
        ),
        // (a phone held on its side is too low for it: the tables have that room, docs/floor-map.md)
        if (!onItsSide(context)) _Legend(booked: plan.holds.isNotEmpty),
      ],
    );
  }
}

class _FloorGridPainter extends CustomPainter {
  const _FloorGridPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    const step = 28.0;
    for (double x = step / 2; x < size.width; x += step) {
      for (double y = step / 2; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_FloorGridPainter old) => old.color != color;
}

class _Legend extends StatelessWidget {
  const _Legend({this.booked = false});

  /// A table is booked for today: the legend says what the time on a table means. On a day with no
  /// reservation it keeps the room.
  final bool booked;

  /// The narrowest screen whose legend has the room for "Booked" beside the rest, in one row.
  static const _bookedFrom = 480.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    Widget dot(String? stage, String label) {
      final (fill, border, _) = _stageStyle(posColors, stage);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: border, width: 2),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          dot(null, 'Free'),
          dot('seated', 'Seated'),
          dot('waiting', 'Course held'),
          dot('fired', 'All fired'),
          // on a phone the row is full: the calendar on a table says it by itself there
          if (booked && MediaQuery.sizeOf(context).width >= _bookedFrom)
            Padding(
              key: const ValueKey('legend-booked'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(bookedIcon, size: 15, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 5),
                  Text('Booked', style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
