part of '../floor_view.dart';

/// Table colours: free, seated (nothing sent yet), waiting (a course is held), fired (everything sent).
Color stageColor(ColorScheme scheme, String? stage) => switch (stage) {
  'seated' => Colors.blue.shade300,
  'waiting' => Colors.orange.shade300,
  'fired' => Colors.green.shade400,
  _ => scheme.surfaceContainerHighest,
};

(Color fill, Color border, Color text) _stageStyle(PosColors colors, String? stage) => switch (stage) {
  'seated' => (colors.seated, colors.seatedBorder, colors.seatedText),
  'waiting' => (colors.waiting, colors.waitingBorder, colors.waitingText),
  'fired' => (colors.fired, colors.firedBorder, colors.firedText),
  _ => (colors.freeTable, colors.freeTableBorder, colors.freeTableText),
};

/// A table on the map, at the size the layout gave it: its shape in the colour of its stage, and on it as
/// much of what there is to say as can be written at a size that reads ([_TableWords]).
class _TableTile extends StatelessWidget {
  const _TableTile({
    required this.place,
    required this.checks,
    required this.clock,
    required this.ringed,
    required this.onTap,
    this.holds = const [],
    this.guests = const [],
    this.faded = false,
    this.picked = false,
    this.onHeld,
  });

  /// Where the map has the table, and how large.
  final TablePlace place;
  final List<TableCheck> checks;

  /// The parties the host seated at this table, from a reservation or the waitlist, the first to sit first
  /// (docs/guest-list.md, "On the floor map"). None at a walk-in's table.
  final List<SeatedParty> guests;

  /// The reservations of today that hold this table, the earliest first (docs/reservations.md).
  final List<TableHold> holds;

  /// The table is being moved, or was tapped and its check is on its way up: it is outlined until the table
  /// it goes to is tapped, or until the check is on the screen.
  final bool picked;

  /// Another server's table while "Mine" is on: it stays where it is and opens on a tap, only fainter.
  final bool faded;

  /// The time as of the last second, which the minutes on the table follow.
  final ValueListenable<int> clock;

  /// The table has a countdown ring: its own border steps back to a faint track for the ring to drain over.
  final bool ringed;
  final VoidCallback onTap;

  /// The table was held down; null where holding does nothing.
  final VoidCallback? onHeld;

  /// How wide a table's own edge is drawn: wider on a busy table, and in proportion to it within bounds.
  static double edge(double side, {required bool busy}) => (busy ? 2.2 : 1.4) * (side / 64).clamp(0.8, 1.25);

  @override
  Widget build(BuildContext context) {
    final posColors = PosColors.of(context);
    final table = place.table;
    final check = checks.firstOrNull;
    final (fill, border, textColor) = _stageStyle(posColors, check?.stage);
    final radius = BorderRadius.circular(place.corner);
    final side = picked
        ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 4)
        : BorderSide(
            color: ringed ? border.withValues(alpha: 0.28) : border,
            width: edge(place.side, busy: check != null),
          );
    final shape = table.round ? CircleBorder(side: side) : RoundedRectangleBorder(borderRadius: radius, side: side);
    return _Faded(
      key: ValueKey('table-look:${table.id}'),
      faded: faded,
      child: Transform.rotate(
        angle: place.turn,
        child: PressableScale(
          pressedScale: 0.94,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            decoration: ShapeDecoration(
              color: fill,
              shape: shape,
              shadows: [
                BoxShadow(
                  color: check == null ? Colors.black.withValues(alpha: 0.05) : border.withValues(alpha: 0.24),
                  blurRadius: check == null ? 5 : 12,
                  offset: Offset(0, check == null ? 2 : 3),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: table.round ? const CircleBorder() : RoundedRectangleBorder(borderRadius: radius),
                onTap: onTap,
                onLongPress: onHeld,
                // The words stand upright however the table is turned, and may be wider than the frame of
                // a table turned on its corner, which is widest across its middle.
                child: Transform.rotate(
                  angle: -place.turn,
                  child: OverflowBox(
                    minWidth: 0,
                    minHeight: 0,
                    maxWidth: double.infinity,
                    maxHeight: double.infinity,
                    // a booked table says so only once it is wanted, which the clock decides
                    child: holds.isEmpty
                        ? _words(false)
                        : _Ticking<bool>(
                            clock: clock,
                            read: (now) => _holdLook(holds, now, seated: check != null) != null,
                            builder: (context, booked) => _words(booked),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(bool booked) => _TableWords(
    place: place,
    checks: checks,
    holds: booked ? holds : const [],
    guests: guests,
    clock: clock,
    ringed: ringed,
  );
}
