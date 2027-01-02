part of '../floor_view.dart';

/// The tables with a check that is [server]'s.
Set<String> tablesOf(FloorPlan plan, StaffMember server) => {
  for (final MapEntry(key: table, value: checks) in plan.status.entries)
    if (checks.any((check) => check.isServedBy(server))) table,
};

/// Another server's table, or the badge on it, while "Mine" is on: fainter, and nothing else about it changes.
/// What is not faded is drawn as it always was, with no layer of its own.
class _Faded extends StatelessWidget {
  const _Faded({super.key, required this.faded, required this.child});

  /// How much of a faded table, its ring and its badge is left to see.
  static const to = 0.45;

  final bool faded;
  final Widget child;

  @override
  Widget build(BuildContext context) => faded ? Opacity(opacity: to, child: child) : child;
}

/// Beside the map while "Mine" is on, on a screen with the room for it: the person's tables as a list, the
/// one that most needs a look first, each with its party, how long it has sat, what it waits on and what it
/// has run up. A tap opens the table and a hold hands it over, as on the map.
class _MyTables extends StatelessWidget {
  const _MyTables({
    required this.plan,
    required this.me,
    required this.tables,
    required this.clock,
    required this.onTable,
    this.onHeld,
  });

  /// The narrowest screen the list is shown on (a tablet on its side, a Mac), and the room it takes there.
  /// On anything narrower the map keeps the whole width.
  static const fitsFrom = 840.0;
  static const width = 300.0;

  final FloorPlan plan;
  final StaffMember me;
  final List<TableSpot> tables;
  final ValueListenable<int> clock;
  final void Function(TableSpot table) onTable;
  final void Function(TableSpot table)? onHeld;

  List<TableCheck> _mineAt(TableSpot table) => [
    for (final check in plan.checksAt(table.id))
      if (check.isServedBy(me)) check,
  ];

  /// The tables as they are listed at [nowMs]: out of time first, then running out, then the rest, and the
  /// one sat longest first among equals.
  List<TableSpot> _listed(int nowMs) {
    int press(TableSpot table) => switch (plan.countdownAt(table.id, nowMs)?.level) {
      TimerLevel.late => 0,
      TimerLevel.warn => 1,
      TimerLevel.ok || null => 2,
    };
    int sat(TableSpot table) => _mineAt(table).map((check) => check.openedMs ?? nowMs).fold(nowMs, math.min);
    return [...tables]..sort((a, b) {
      final byPress = press(a).compareTo(press(b));
      if (byPress != 0) return byPress;
      final bySat = sat(a).compareTo(sat(b));
      return bySat != 0 ? bySat : a.label.compareTo(b.label);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const ValueKey('my-tables'),
      width: width,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border(left: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('My tables', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
                Text(
                  ServerLoad.of(plan, me).inWords,
                  style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: tables.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No table is yours right now. Tap a free table to seat a party.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  )
                // Listed again only when the clock moves a table up or down the list.
                : _Ticking<String>(
                    clock: clock,
                    read: (now) => _listed(now).map((table) => table.id).join(' '),
                    builder: (context, _) => ListView(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      children: [
                        for (final table in _listed(clock.value))
                          _MyTableRow(
                            key: ValueKey('my-table:${table.id}'),
                            plan: plan,
                            table: table,
                            checks: _mineAt(table),
                            clock: clock,
                            onTap: () => onTable(table),
                            onHeld: onHeld == null ? null : () => onHeld!(table),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One of the person's tables in the list beside the map.
class _MyTableRow extends StatelessWidget {
  const _MyTableRow({
    super.key,
    required this.plan,
    required this.table,
    required this.checks,
    required this.clock,
    required this.onTap,
    this.onHeld,
  });

  final FloorPlan plan;
  final TableSpot table;

  /// The person's checks on the table: one, but for a table split between parties.
  final List<TableCheck> checks;
  final ValueListenable<int> clock;
  final VoidCallback onTap;
  final VoidCallback? onHeld;

  /// What the table waits on when the location times no stage: the words of the legend.
  static String _stageInWords(String stage) => switch (stage) {
    'seated' => 'Nothing sent yet',
    'waiting' => 'A course is held',
    _ => 'Everything sent',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = PosColors.of(context);
    final check = checks.first;
    final (fill, border, ink) = _stageStyle(colors, check.stage);
    final guests = checks.every((c) => c.guests == null) ? null : checks.fold<int>(0, (n, c) => n + (c.guests ?? 0));
    final party = guests == null ? '' : '$guests ${guests == 1 ? 'guest' : 'guests'} · ';
    final more = checks.length > 1 ? ' · ${checks.length} checks' : '';
    final seated = plan.guestsOf(checks); // whose table it is, when the host seated them from the book or the list
    return InkWell(
      onTap: onTap,
      onLongPress: onHeld,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border, width: 2),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    table.label,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: ink),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              // The minutes, what the table waits on and whether its food is ready follow the clock; nothing
              // else here does.
              child: _Ticking<(int, TimerLevel?, String, int)>(
                clock: clock,
                read: (now) {
                  final at = plan.countdownAt(table.id, now);
                  return (
                    checks.map((c) => c.minutesOpen(now)).fold(0, math.max),
                    at?.level,
                    at == null ? _stageInWords(check.stage) : countdownInWords(at),
                    checks.fold(0, (n, c) => n + c.readyAt(now)),
                  );
                },
                builder: (context, shown) {
                  final (minutes, level, waits, ready) = shown;
                  final (readyFill, readyInk) = readyColors(context);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$party$minutes min$more',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(fontFeatures: PosTheme.tabular),
                            ),
                          ),
                          if (checks.length == 1 && check.total != null)
                            Text(
                              dollars(check.total!),
                              style: theme.textTheme.titleSmall?.copyWith(fontFeatures: PosTheme.tabular),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      // whose table it is, with the tags they carry: the list has the room the map has not
                      if (seated.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Wrap(
                            key: ValueKey('my-table-guests:${table.id}'),
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (final guest in seated) ...[
                                if (guest.name.isNotEmpty)
                                  Text(
                                    guest.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                for (final tag in guest.tags) GuestTagMark(tag),
                              ],
                            ],
                          ),
                        ),
                      // Food the kitchen has made for the table comes first: it is getting cold
                      if (ready > 0)
                        Container(
                          key: ValueKey('my-table-ready:${table.id}'),
                          margin: const EdgeInsets.only(top: 1, bottom: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: readyFill, borderRadius: BorderRadius.circular(6)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(readyIcon, size: 14, color: readyInk),
                              const SizedBox(width: 4),
                              Text(
                                readyInWords(ready),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: readyInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      // Running out or out of time: the words wear the map's badge colours, which read on
                      // a light screen and a dark one alike.
                      if (level == TimerLevel.warn || level == TimerLevel.late)
                        Container(
                          margin: const EdgeInsets.only(top: 1),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: level == TimerLevel.late ? colors.timerLate : colors.timerWarn,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: UnbrokenText(
                            waits,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: level == TimerLevel.late ? colors.timerLateText : colors.timerWarnText,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else
                        UnbrokenText(
                          waits,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
