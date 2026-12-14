part of '../floor_view.dart';

/// The badge on a table whose countdown is running out or over: what it waits on, and the minutes left
/// ("3m") or over ("+2m"). On a table too small for both it is the minutes alone.
class _TimerBadge extends StatelessWidget {
  const _TimerBadge({super.key, required this.level, required this.stage, required this.text, required this.side});

  final TimerLevel level;
  final String stage;
  final String text;

  /// The shorter side of the table it is on, in points: what its own size goes by.
  final double side;

  static double _type(double side) => (side * 0.17).clamp(9.5, 12.0);
  static bool _brief(double side) => side < 40;

  /// The room a badge is given on the map: on the table's edge straight above its middle. A table turned
  /// on its corner wears it a little inside its point, clear of the table above.
  static Rect frame(TablePlace place) {
    final type = _type(place.side), high = type * 1.8;
    return Rect.fromCenter(
      center: place.center.translate(
        0,
        (place.turned ? high * (_brief(place.side) ? 0.12 : 0.3) : -high * 0.14) - place.above,
      ),
      width: type * (_brief(place.side) ? 3.8 : 5.6),
      height: high,
    );
  }

  /// How far down from the table's uppermost point the badge reaches: what is written on the table
  /// starts below that.
  static double covers(TablePlace place) =>
      frame(place).center.dy + _type(place.side) * 0.72 - (place.center.dy - place.above);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final late = level == TimerLevel.late;
    final ink = late ? colors.timerLateText : colors.timerWarnText;
    final type = _type(side);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: type * 0.45, vertical: type * 0.12),
          decoration: BoxDecoration(
            color: late ? colors.timerLate : colors.timerWarn,
            borderRadius: BorderRadius.circular(type),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 3, offset: const Offset(0, 1)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_brief(side)) ...[Icon(stageIcon(stage), size: type, color: ink), SizedBox(width: type * 0.2)],
              Text(
                text,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: type,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: PosTheme.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The badge on a table with dishes the kitchen marked made that have not gone out: "2 ready". It stands on
/// the table's lower edge, so a table can wear it and its countdown's badge at once. On a table too small
/// for the word it is the mark and the count.
class _ReadyBadge extends StatelessWidget {
  const _ReadyBadge({super.key, required this.count, required this.side});

  final int count;

  /// The shorter side of the table it is on, in points: what its own size goes by.
  final double side;

  static double _type(double side) => (side * 0.17).clamp(9.5, 12.0);
  static bool _brief(double side) => side < 48;

  /// The room a badge is given on the map: on the table's edge straight below its middle.
  static Rect frame(TablePlace place) {
    final type = _type(place.side), high = type * 1.8;
    return Rect.fromCenter(
      center: place.center.translate(0, place.above - (place.turned ? high * 0.3 : -high * 0.14)),
      width: type * (_brief(place.side) ? 3.6 : 6.4),
      height: high,
    );
  }

  /// How far up from the table's lowest point the badge reaches: what is written on the table ends
  /// above that.
  static double covers(TablePlace place) =>
      place.center.dy + place.above - (frame(place).center.dy - _type(place.side) * 0.72);

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = readyColors(context);
    final type = _type(side);
    return Center(
      // (a count of two figures, or a wider typeface, is drawn smaller sooner than cut off)
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: type * 0.45, vertical: type * 0.12),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(type),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 3, offset: const Offset(0, 1)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(readyIcon, size: type, color: ink),
              SizedBox(width: type * 0.2),
              Text(
                _brief(side) ? '$count' : '$count ready',
                semanticsLabel: readyInWords(count),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: type,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: PosTheme.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a table too small to say it still shows: that it is wanted for a booking (the mark of one, in the
/// colour its time would have) and that a guest at it carries a tag (a star). A small mark on the table's
/// edge, in the layer of the badges: at the upper corners of a table with no countdown; under a countdown,
/// whose badge stands between those, at the lower corners, and beside the table's middle when dishes wait
/// there as well. Nothing on a table that says the same in words or beside its name.
class _EdgeMark extends StatelessWidget {
  const _EdgeMark({
    required this.place,
    required this.checks,
    required this.holds,
    required this.guests,
    required this.clock,
    required this.ringed,
    required this.star,
  });

  final TablePlace place;
  final List<TableCheck> checks;
  final List<TableHold> holds;
  final List<SeatedParty> guests;
  final ValueListenable<int> clock;
  final bool ringed;

  /// The star of a tagged guest, on the table's right; otherwise the mark of a booking, on its left.
  final bool star;

  static double _type(double side) => (side * 0.31).clamp(8.0, 10.0);

  /// The room the mark is given on the map: at the corner of an upright table, a little inside it; on the
  /// edge of a round table and of one turned on its corner a little outside, in the corner of the table's
  /// frame that the table leaves empty, clear of its name.
  static Rect frame(TablePlace place, {required bool star, required bool ringed, required bool ready}) {
    final type = _type(place.side);
    final (across, down) = place.reach;
    final left = !ringed
        ? Offset(-across, -down)
        : !ready
        ? Offset(-across, down)
        : const Offset(-1, 0);
    final way = star ? Offset(-left.dx, left.dy) : left;
    final inside = place.table.round
        ? -type * 0.15
        : place.turned
        ? -type * 0.3
        : type * 0.3 + place.corner * 0.29;
    return Rect.fromCenter(
      center: place.center + place.edgeToward(way) - way / way.distance * inside,
      width: type * 2,
      height: type * 1.6,
    );
  }

  @override
  Widget build(BuildContext context) {
    final check = checks.firstOrNull;
    return _Ticking<_HoldLook?>(
      // (as the words on the table: it follows the clock only where a booking's colour turns)
      clock: clock,
      read: (now) => holds.isEmpty ? null : _holdLook(holds, now, seated: check != null),
      builder: (context, look) {
        final colors = PosColors.of(context);
        final (holdLeft, starLeft) = _TableWords(
          place: place,
          checks: checks,
          holds: look == null ? const [] : holds,
          guests: guests,
          clock: clock,
          ringed: ringed,
        ).left(colors, _TableWords.larger(context));
        if (!(star ? starLeft : holdLeft)) return const SizedBox.shrink();
        final (fill, border, ink) = _stageStyle(colors, check?.stage);
        final type = _type(place.side);
        return Center(
          child: star
              ? Container(
                  width: type * 1.36,
                  height: type * 1.36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: border,
                    shape: BoxShape.circle,
                    border: Border.all(color: fill, width: 1),
                  ),
                  child: Icon(
                    taggedIcon,
                    key: ValueKey('table-guest-tagged:${place.table.id}'),
                    size: type,
                    color: fill,
                    semanticLabel: 'seated here: ${guestsInWords(guests)}',
                  ),
                )
              : _HoldMark(
                  key: ValueKey('table-hold:${place.table.id}'),
                  look: look!,
                  named: false,
                  brief: true,
                  ink: ink,
                  line: border,
                  size: type,
                  backing: fill,
                ),
        );
      },
    );
  }
}

/// The tag on a table whose check was rung on the old DOS POS and is read from it (docs/old-pos-orders.md):
/// "DOS", on the table's edge in the layer of the badges, so that a table of any size wears it. It stands
/// where the star of a tagged guest would ([_EdgeMark]): no host here seated the party of such a check.
class _OriginTag extends StatelessWidget {
  const _OriginTag({super.key, required this.place, required this.stage});

  final TablePlace place;

  /// The stage of the check, for the colours of its table.
  final String stage;

  static double _type(double side) => (side * 0.17).clamp(8.5, 10.5);

  /// The room the tag is given on the map: about the corner where the star would stand.
  static Rect frame(TablePlace place, {required bool ringed, required bool ready}) {
    final type = _type(place.side);
    return Rect.fromCenter(
      center: _EdgeMark.frame(place, star: true, ringed: ringed, ready: ready).center,
      width: type * 2.9,
      height: type * 1.5,
    );
  }

  @override
  Widget build(BuildContext context) {
    final (fill, border, _) = _stageStyle(PosColors.of(context), stage);
    final type = _type(place.side);
    return Center(
      child: Semantics(
        label: 'from the old POS',
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: type * 0.4),
          decoration: BoxDecoration(
            color: border,
            borderRadius: BorderRadius.circular(type),
            border: Border.all(color: fill, width: 1),
          ),
          child: ExcludeSemantics(
            child: Text(
              'DOS',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: type,
                height: 1.2,
                fontWeight: FontWeight.w800,
                color: fill,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
