part of '../floor_view.dart';

/// One table's ring: the line round its edge, clockwise.
class _Ring {
  _Ring({required this.place, required Path path, required this.calm, this.faded = false, this.cameFrom})
    : metric = path.computeMetrics().first {
    twelve = _twelve();
  }

  /// How wide the line is on a table whose shorter side is [side] points: a little wider as the countdown
  /// runs out and when it is over, and in proportion to the table within bounds, so that it reads on a
  /// seat at the bar and is not a band on a large round.
  static double width(TimerLevel level, double side) => _widths[level]! * (side / 64).clamp(0.62, 1.3);
  static const _widths = {TimerLevel.ok: 3.4, TimerLevel.warn: 4.2, TimerLevel.late: 4.6};

  /// How far inside the table's edge the middle of the line runs, and how far in the line reaches at its
  /// widest: what is written on the table keeps clear of that. On a table of some size the line runs just
  /// inside the edge; the smaller the table the further out, until on the smallest it runs on the edge
  /// itself and leaves the table's name the room it needs.
  static double inset(double side) => (width(TimerLevel.late, side) / 2 + 0.6) * ((side - 28) / 16).clamp(0.0, 1.0);
  static double reach(double side) => inset(side) + width(TimerLevel.late, side) / 2;

  /// The table it runs round, where the map has it.
  final TablePlace place;

  String get tableId => place.table.id;
  Offset get center => place.center;
  final PathMetric metric;

  /// How far along the line twelve o'clock is: the point straight above the table's middle on the screen,
  /// however the table is turned. Every countdown is read from there.
  late final double twelve;

  /// The ring's colour while nothing is pressing: the table's own border colour.
  final Color calm;

  /// Another server's table while "Mine" is on: its ring and badge are as faint as the table.
  final bool faded;

  /// Where the table was, while the tables glide to new places: the ring and the badge go with it.
  final Rect? cameFrom;

  /// Where a [part] on the table's edge is while the table is still where it [cameFrom].
  Rect? follow(Rect part) => _following(part, place.box, cameFrom);

  /// The whole line.
  Path get whole => metric.extractPath(0, metric.length);

  /// What is left of a countdown: from twelve o'clock, clockwise, [left] of the way round. As the time goes
  /// its far end draws back counter-clockwise to twelve, like the hand of a kitchen timer going to zero.
  Path remaining(double left) {
    final length = metric.length, end = twelve + length * left;
    if (left >= 1) return whole;
    if (end <= length) return metric.extractPath(twelve, end);
    return metric.extractPath(twelve, length)..extendWithPath(metric.extractPath(0, end - length), Offset.zero);
  }

  double _twelve() {
    // How far round from straight up the point [at] along the line is, clockwise: 0 up to a full turn.
    double turn(double at) {
      final to = metric.getTangentForOffset(at)!.position - center;
      final angle = math.atan2(to.dx, -to.dy);
      return angle < 0 ? angle + 2 * math.pi : angle;
    }

    final first = turn(0);
    if (first < 1e-6) return 0; // a table that is not turned: its line starts at twelve
    // The line goes clockwise round the middle, so the turn grows along it until it passes twelve and starts
    // over below where it began: halve the stretch that holds that point.
    var before = 0.0, after = metric.length;
    for (var i = 0; i < 24; i++) {
      final mid = (before + after) / 2;
      if (turn(mid) >= first) {
        before = mid;
      } else {
        after = mid;
      }
    }
    return after;
  }

  static _Ring of(TablePlace place, Color calm, {bool faded = false, Rect? cameFrom}) {
    final inset = _Ring.inset(place.side);
    final box = Rect.fromCenter(center: Offset.zero, width: place.w, height: place.h).deflate(inset);
    final path = Path();
    if (place.table.round) {
      // Two halves, so the line starts at the top whatever a full turn in one piece would start at.
      final circle = Rect.fromCircle(center: Offset.zero, radius: box.shortestSide / 2);
      path
        ..arcTo(circle, -math.pi / 2, math.pi, true)
        ..arcTo(circle, math.pi / 2, math.pi, false);
    } else {
      final r = Radius.circular(math.max(place.corner - inset, 0));
      path
        ..moveTo(0, box.top)
        ..lineTo(box.right - r.x, box.top)
        ..arcToPoint(Offset(box.right, box.top + r.y), radius: r)
        ..lineTo(box.right, box.bottom - r.y)
        ..arcToPoint(Offset(box.right - r.x, box.bottom), radius: r)
        ..lineTo(box.left + r.x, box.bottom)
        ..arcToPoint(Offset(box.left, box.bottom - r.y), radius: r)
        ..lineTo(box.left, box.top + r.y)
        ..arcToPoint(Offset(box.left + r.x, box.top), radius: r)
        ..close();
    }
    final placed = Matrix4.translationValues(place.center.dx, place.center.dy, 0)..rotateZ(place.turn);
    return _Ring(place: place, path: path.transform(placed.storage), calm: calm, faded: faded, cameFrom: cameFrom);
  }
}

/// The rings of the tables on the map, with the plan their countdowns are read from.
class _Rings {
  const _Rings(this.plan, this.all, this.colors, {this.fine = 1, this.still = false});

  /// A ring for each table of [layout] that has a check waiting on a stage the location times.
  factory _Rings.of(
    FloorPlan plan,
    FloorLayout layout, {
    required PosColors colors,
    bool Function(String tableId)? faded,
    Rect? Function(TableSpot table)? cameFrom,
    double fine = 1,
    bool still = false,
  }) => _Rings(
    plan,
    [
      for (final place in layout.places)
        // Whether a table has a countdown does not depend on the time, only where it stands does.
        if (plan.countdownAt(place.table.id, 0) != null)
          _Ring.of(
            place,
            _stageStyle(colors, plan.checksAt(place.table.id).firstOrNull?.stage).$2,
            faded: faded?.call(place.table.id) ?? false,
            cameFrom: cameFrom?.call(place.table),
          ),
    ],
    colors,
    fine: fine,
    still: still,
  );

  final FloorPlan plan;
  final List<_Ring> all;
  final PosColors colors;

  /// How many steps a ring is seen to take over a point of its length: it is repainted at each.
  final double fine;

  /// The person asked their device for less motion: the rings move once a second and the flash is a switch.
  final bool still;

  bool has(String tableId) => all.any((ring) => ring.tableId == tableId);

  /// How the rings stand at [nowMs]. `look` is a number that is the same for as long as they would be
  /// painted the same: each ring's level, how much of it is left to the nearest step of its length, and for
  /// one that is out of time how bright its flash is. The layer is repainted when that moves and not
  /// otherwise. `levels` moves when a ring changes level, which is when the words on the map (a badge, the
  /// count of tables to look at) have something new to say. `next` is how many ms it is until the soonest
  /// ring takes its next step: 0 while one is flashing, null when none moves by itself.
  ({int look, int levels, int? next}) read(int nowMs) {
    var look = 17, levels = 17;
    int? next;
    for (final ring in all) {
      final at = plan.countdownAt(ring.tableId, nowMs);
      if (at == null) continue;
      final late = at.level == TimerLevel.late;
      final steps = ring.metric.length * fine;
      look = Object.hash(
        look,
        at.level,
        at.isUp ? -1 : (at.left * steps).round(),
        late ? (flash(nowMs) * 64).round() : 0,
      );
      levels = Object.hash(levels, at.level, at.isUp);
      final wait = late ? 0 : (at.isUp || steps <= 0 ? null : (at.spanMs / steps).ceil());
      if (wait != null && (next == null || wait < next)) next = wait;
    }
    return (look: look, levels: levels, next: still ? null : next);
  }

  /// How bright a ring out of time is at [nowMs], 1 at its brightest and 0 at its dimmest: it swells and
  /// fades once every two seconds, bright on the even second and dim on the odd one.
  double flash(int nowMs) =>
      still ? ((nowMs ~/ 1000).isEven ? 1 : 0) : 0.5 + 0.5 * math.cos(nowMs % 2000 / 1000 * math.pi);

  /// How much of its colour a ring out of time keeps at its dimmest.
  static const dim = 0.35;
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.rings, required this.clock, required Listenable look, required this.glide})
    : super(repaint: Listenable.merge([look, glide]));

  final _Rings rings;
  final ValueListenable<int> clock;

  /// How far the tables are on their way to new places: each ring is drawn where its table is.
  final Animation<double> glide;

  @override
  void paint(Canvas canvas, Size size) {
    final now = clock.value;
    final colors = rings.colors;
    final paint = Paint()..style = PaintingStyle.stroke;
    final onTheWay = glide.value < 1;
    for (final ring in rings.all) {
      final at = rings.plan.countdownAt(ring.tableId, now);
      if (at == null) continue;
      final from = onTheWay ? ring.cameFrom : null;
      if (from != null) {
        final to = ring.place.box, here = Rect.lerp(from, to, glide.value)!;
        canvas
          ..save()
          ..translate(here.center.dx, here.center.dy)
          ..scale(to.width <= 0 ? 1 : here.width / to.width)
          ..translate(-to.center.dx, -to.center.dy);
      }
      paint.strokeWidth = _Ring.width(at.level, ring.place.side);
      final seen = ring.faded ? _Faded.to : 1.0;
      switch (at.level) {
        case TimerLevel.late:
          // Time is up: the whole ring again, in red, swelling and fading.
          paint.color = colors.timerLate.withValues(alpha: (_Rings.dim + (1 - _Rings.dim) * rings.flash(now)) * seen);
          canvas.drawPath(ring.whole, paint);
        case TimerLevel.warn || TimerLevel.ok:
          final colour = at.level == TimerLevel.warn ? colors.timerWarn : ring.calm;
          paint.color = colour.withValues(alpha: colour.a * seen);
          // What is left of the ring, unwinding counter-clockwise to twelve o'clock; a stage that only
          // nudges stands whole in amber once its time is up.
          canvas.drawPath(at.isUp ? ring.whole : ring.remaining(at.left), paint);
      }
      if (from != null) canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.rings != rings || old.clock != clock;
}
