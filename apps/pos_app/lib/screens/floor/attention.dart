part of '../floor_view.dart';

/// The tables that need a look: the list a tap on their count opens, with the count itself and the words
/// and marks for what a table waits on.
mixin _FloorAttention on _FloorCore, _FloorClock {
  /// The tables that need a look, the most pressing first, each with what it waits on in words; a tap opens
  /// the table. With [only], just those tables: a person's own while "Mine" is on.
  Future<void> _showAttention(FloorPlan plan, {Set<String>? only}) async {
    final now = _nowMs();
    final rows = [
      for (final table in plan.tables)
        if (only == null || only.contains(table.id))
          if (plan.countdownAt(table.id, now) case final at? when at.level != TimerLevel.ok) (table, at),
    ]..sort((a, b) => b.$2.moreUrgentThan(a.$2) ? 1 : (a.$2.moreUrgentThan(b.$2) ? -1 : 0));
    final picked = await showSheet<TableSpot>(
      context,
      builder: (context) {
        final posColors = PosColors.of(context);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: ListView(
              shrinkWrap: true,
              children: [
                if (rows.isEmpty)
                  ListTile(
                    title: Text(
                      only == null ? 'No table needs a look right now' : 'None of your tables needs a look right now',
                    ),
                  ),
                for (final (table, at) in rows)
                  ListTile(
                    key: ValueKey('attention:${table.id}'),
                    leading: CircleAvatar(
                      backgroundColor: at.level == TimerLevel.late ? posColors.timerLate : posColors.timerWarn,
                      foregroundColor: at.level == TimerLevel.late ? posColors.timerLateText : posColors.timerWarnText,
                      child: Icon(stageIcon(at.stage), size: 20),
                    ),
                    title: Text('${table.label} · ${timerStageLabel(at.stage)}'),
                    subtitle: UnbrokenText(countdownInWords(at)),
                    // (a name has a part of the row and no more: a long one left the words no room at all)
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: Text(
                        shortName(plan.checksAt(table.id).firstOrNull?.server),
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    onTap: () => Navigator.of(context).pop(table),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) widget.onTable(plan, picked);
  }
}

/// How many tables are out of time and how many are running out: on the whole floor, or among [only].
(int, int) _needingALook(FloorPlan plan, int nowMs, {Set<String>? only}) {
  var late = 0, soon = 0;
  for (final table in plan.status.keys) {
    if (only != null && !only.contains(table)) continue;
    switch (plan.countdownAt(table, nowMs)?.level) {
      case TimerLevel.late:
        late++;
      case TimerLevel.warn:
        soon++;
      case TimerLevel.ok || null:
    }
  }
  return (late, soon);
}

/// A countdown as a sentence: "Held 18 min · 7 min left", "Seated 12 min with no order · 2 min over".
String countdownInWords(Countdown at) {
  final waited = switch (at.stage) {
    'sat' => 'Seated ${at.elapsedMinutes} min with no order',
    'unsent' => 'Dishes waiting ${at.elapsedMinutes} min to be sent',
    'held' => 'Held ${at.elapsedMinutes} min',
    'fired' => '${at.elapsedMinutes} min since the last dish was sent',
    _ => '${at.elapsedMinutes} min',
  };
  final left = !at.isUp
      ? '${at.minutes} min left'
      : at.minutes == 0
      ? 'time is up'
      : '${at.minutes} min over';
  return '$waited · $left';
}

/// The mark for what a table waits on: a seat (nothing ordered), an arrow (not sent), a pause (held), a
/// service bell (everything sent: look in on the table).
IconData stageIcon(String stage) => switch (stage) {
  'sat' => Icons.event_seat_rounded,
  'unsent' => Icons.send_rounded,
  'held' => Icons.pause_rounded,
  'fired' => Icons.room_service_rounded,
  _ => Icons.timer_outlined,
};

/// How many tables need a look, beside the count of open tables: red for tables out of time, amber for
/// ones running out. Nothing while every table is fine. A tap lists them.
class _AttentionPill extends StatelessWidget {
  const _AttentionPill({required this.late, required this.soon, required this.onTap});

  final int late, soon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (late + soon == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = PosColors.of(context);
    Widget count(int n, Color fill, Color ink) => Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10)),
      child: Text(
        '$n',
        style: theme.textTheme.labelMedium?.copyWith(
          color: ink,
          fontWeight: FontWeight.w800,
          fontFeatures: PosTheme.tabular,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 12),
      child: Tooltip(
        message: 'Tables that need a look',
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          shape: StadiumBorder(side: BorderSide(color: late > 0 ? colors.timerLate : colors.timerWarn)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('attention'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timer_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                  if (late > 0) count(late, colors.timerLate, colors.timerLateText),
                  if (soon > 0) count(soon, colors.timerWarn, colors.timerWarnText),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
