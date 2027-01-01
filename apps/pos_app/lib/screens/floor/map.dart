part of '../floor_view.dart';

/// The map itself: every table in its place with its ring, its badges and the marks on its edge, each
/// gliding with its table when the room shown changes.
mixin _FloorMap on _FloorCore, _FloorClock, _FloorRooms {
  /// The map itself, on [size] points of screen: the rooms' frames (on the whole floor), the tables, their
  /// countdown rings and the badges on their edges.
  Widget _map(
    BuildContext context,
    FloorPlan plan,
    FloorGrowth growth,
    Size size,
    bool Function(String) faded, {
    bool listed = false,
  }) {
    final posColors = PosColors.of(context);
    final layout = _layoutFor(growth, size, listed ? null : _floated(context, size));
    // While the tables glide: where each was, and the ones that are on their way off the screen.
    final from = _from;
    Rect? cameFrom(TableSpot table) => from == null ? null : (from[table.id] ?? from.project(table)).box;
    final leaving = [
      if (from != null)
        for (final place in from.places)
          if (layout[place.table.id] == null) place,
    ];
    final rings = _rings = _Rings.of(
      plan,
      layout,
      colors: posColors,
      faded: faded,
      cameFrom: cameFrom,
      // A quarter of a pixel of the screen at a time: finer than the eye follows.
      fine: MediaQuery.devicePixelRatioOf(context) * 4,
      still: MediaQuery.disableAnimationsOf(context),
    );
    final frames = _room == null ? layout.rooms(above: _RoomOutline.nameHigh + 4) : const <String, Rect>{};
    Widget tile(TablePlace place, {bool leaves = false}) => _TableTile(
      place: place,
      checks: plan.checksAt(place.table.id),
      holds: plan.holds[place.table.id] ?? const [],
      guests: plan.guestsAt(place.table.id),
      clock: _clock,
      ringed: !leaves && rings.has(place.table.id),
      faded: faded(place.table.id),
      picked: place.table.id == widget.moving || place.table.id == widget.opening,
      onTap: () => widget.onTable(plan, place.table),
      onHeld: widget.onTableHeld == null ? null : () => widget.onTableHeld!(plan, place.table),
    );
    Rect markAt(TablePlace place, bool star) => _EdgeMark.frame(
      place,
      star: star,
      ringed: rings.has(place.table.id),
      ready: plan.checksAt(place.table.id).any((check) => check.ready > 0),
    );
    Rect originAt(TablePlace place) => _OriginTag.frame(
      place,
      ringed: rings.has(place.table.id),
      ready: plan.checksAt(place.table.id).any((check) => check.ready > 0),
    );
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final r in plan.rooms)
            if (frames[r.id] case final frame?)
              Positioned.fromRect(
                key: ValueKey('room:${r.id}'),
                rect: frame,
                child: _RoomOutline(
                  name: r.name,
                  size: frame.size,
                  tables: [
                    for (final place in layout.places)
                      if (place.bounds.overlaps(frame)) place.bounds.shift(-frame.topLeft),
                  ],
                  fadeIn: from == null ? null : _glided,
                  onTap: () => _show(r.id),
                ),
              ),
          // A table on its way off the screen keeps its look until it is gone, and takes no tap.
          for (final place in leaving)
            _Placed(
              key: ValueKey(place.table.id),
              glide: _glided,
              from: place.box,
              to: layout.project(place.table).box,
              size: place.box.size,
              child: IgnorePointer(child: tile(place, leaves: true)),
            ),
          for (final place in layout.places)
            _Placed(
              key: ValueKey(place.table.id),
              glide: _glided,
              from: cameFrom(place.table),
              to: place.box,
              size: place.box.size,
              child: tile(place),
            ),
          // Every table's countdown ring, in one layer of its own: the rings moving repaints this and
          // nothing else, and only when one of them would look different.
          if (rings.all.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('timer-rings'),
                    painter: _RingsPainter(rings: rings, clock: _ringsClock, look: _ringsLook, glide: _glided),
                  ),
                ),
              ),
            ),
          for (final ring in rings.all)
            _Placed(
              key: ValueKey('timer-badge-at:${ring.tableId}'),
              glide: _glided,
              from: ring.follow(_TimerBadge.frame(ring.place)),
              to: _TimerBadge.frame(ring.place),
              size: _TimerBadge.frame(ring.place).size,
              child: IgnorePointer(
                child: _Ticking<(TimerLevel, String, String)?>(
                  clock: _clock,
                  read: (now) {
                    final at = plan.countdownAt(ring.tableId, now);
                    return at == null || at.level == TimerLevel.ok ? null : (at.level, at.stage, at.short);
                  },
                  builder: (context, shown) => shown == null
                      ? const SizedBox.shrink()
                      : _Faded(
                          faded: ring.faded,
                          child: _TimerBadge(
                            key: ValueKey('timer-badge:${ring.tableId}'),
                            level: shown.$1,
                            stage: shown.$2,
                            text: shown.$3,
                            side: ring.place.side,
                          ),
                        ),
                ),
              ),
            ),
          // Dishes the kitchen marked made that wait to be carried: a badge on the table's lower edge (the
          // countdown's is on the upper), until they went out or have waited too long to still be there.
          for (final place in layout.places)
            if (plan.checksAt(place.table.id).any((check) => check.ready > 0))
              _Placed(
                key: ValueKey('ready-badge-at:${place.table.id}'),
                glide: _glided,
                from: _following(_ReadyBadge.frame(place), place.box, cameFrom(place.table)),
                to: _ReadyBadge.frame(place),
                size: _ReadyBadge.frame(place).size,
                child: IgnorePointer(
                  child: _Ticking<int>(
                    clock: _clock,
                    read: (now) => plan.readyAt(place.table.id, now),
                    builder: (context, count) => count == 0
                        ? const SizedBox.shrink()
                        : _Faded(
                            faded: faded(place.table.id),
                            child: _ReadyBadge(
                              key: ValueKey('ready-badge:${place.table.id}'),
                              count: count,
                              side: place.side,
                            ),
                          ),
                  ),
                ),
              ),
          // What a table too small to say it still shows on its edge: that it is wanted for a booking, and
          // that a guest at it carries a tag.
          for (final place in layout.places)
            for (final star in [false, true])
              if (star
                  ? plan.checksAt(place.table.id).isNotEmpty &&
                        // (the tag of a check from the old POS stands where the star would)
                        !plan.checksAt(place.table.id).first.oldPos &&
                        plan.guestsAt(place.table.id).any((party) => party.tags.isNotEmpty)
                  : plan.holds[place.table.id]?.isNotEmpty ?? false)
                _Placed(
                  key: ValueKey('${star ? 'tagged' : 'booked'}-mark-at:${place.table.id}'),
                  glide: _glided,
                  from: _following(markAt(place, star), place.box, cameFrom(place.table)),
                  to: markAt(place, star),
                  size: markAt(place, star).size,
                  child: IgnorePointer(
                    child: _Faded(
                      faded: faded(place.table.id),
                      child: _EdgeMark(
                        place: place,
                        checks: plan.checksAt(place.table.id),
                        holds: plan.holds[place.table.id] ?? const [],
                        guests: plan.guestsAt(place.table.id),
                        clock: _clock,
                        ringed: rings.has(place.table.id),
                        star: star,
                      ),
                    ),
                  ),
                ),
          // A table whose check was rung on the old DOS POS says so, whatever its size.
          for (final place in layout.places)
            if (plan.checksAt(place.table.id).firstOrNull case final check? when check.oldPos)
              _Placed(
                key: ValueKey('old-pos-tag-at:${place.table.id}'),
                glide: _glided,
                from: _following(originAt(place), place.box, cameFrom(place.table)),
                to: originAt(place),
                size: originAt(place).size,
                child: IgnorePointer(
                  child: _Faded(
                    faded: faded(place.table.id),
                    child: _OriginTag(key: ValueKey('old-pos-tag:${place.table.id}'), place: place, stage: check.stage),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Where a [part] of a table (a badge on its edge, its ring) is while the table is at [from] on its way to
/// [to]: as far from the table's middle and as large as the table is then, in proportion. Null with no
/// [from]: the part is where it belongs.
Rect? _following(Rect part, Rect to, Rect? from) {
  if (from == null || to.width <= 0) return null;
  final by = from.width / to.width;
  return Rect.fromCenter(
    center: from.center + (part.center - to.center) * by,
    width: part.width * by,
    height: part.height * by,
  );
}

/// A part of the map in its place: at [to], and on the way there from [from] while the tables glide. It is
/// built once, at the [size] it has when it has arrived, and only drawn smaller or larger on the way: a
/// glide lays out and repaints, and builds nothing.
class _Placed extends AnimatedWidget {
  const _Placed({
    super.key,
    required Animation<double> glide,
    required this.from,
    required this.to,
    required this.size,
    required this.child,
  }) : super(listenable: glide);

  final Rect? from;
  final Rect to;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final at = (listenable as Animation<double>).value;
    final from = this.from;
    return Positioned.fromRect(
      rect: from == null || at >= 1 ? to : Rect.lerp(from, to, at)!,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(size: size, child: child),
      ),
    );
  }
}
