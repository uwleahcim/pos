import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'lot_comp_dialog.dart' show dishes;
import 'theme.dart';

/// Where dishes go at their own table: a [seat], or the table as a whole (null). With [all], every dish of
/// the seat they are on goes, not only the ones in hand.
class ToSeat {
  const ToSeat(this.seat, {this.all = false});

  final int? seat;
  final bool all;
}

/// The dishes of [order] that [picked] stands for with "all of the seat's dishes": every one on the seat
/// they share, or [picked] itself while they are on several, or are all there is on it.
List<Line> withTheirSeat(Order order, List<Line> picked) {
  final seat = picked.firstOrNull?.seat;
  if (picked.isEmpty || picked.any((line) => line.seat != seat)) return picked;
  final theirs = [
    for (final line in order.activeLines)
      if (line.seat == seat) line,
  ];
  return theirs.length > picked.length ? theirs : picked;
}

/// "seat 2", or "the table" for what is on no seat.
String seatWords(int? seat) => seat == null ? 'the table' : 'seat $seat';

/// Asks which seat the dishes in hand go to (docs/moves.md, "Moving dishes to another seat"): the table, each
/// seat with what is on it and the allergy noted for it, and one seat more. The one they are on is lit. When
/// they are on one seat together with others, one tap on the chip takes those too: the guest changed places.
/// Pops the [ToSeat], or null when nobody picks.
class SeatSheet extends StatefulWidget {
  const SeatSheet({
    super.key,
    required this.order,
    required this.lines,
    required this.seats,
    this.allergenNames = const {},
  });

  final Order order;

  /// The dishes in hand.
  final List<Line> lines;

  /// How many seats the table has now.
  final int seats;
  final Map<String, String> allergenNames;

  @override
  State<SeatSheet> createState() => _SeatSheetState();
}

class _SeatSheetState extends State<SeatSheet> {
  bool _all = false;

  /// The dishes on each seat, the table's under null.
  late final Map<int?, int> _on = _counted();

  Map<int?, int> _counted() {
    final on = <int?, int>{};
    for (final line in widget.order.activeLines) {
      on[line.seat] = (on[line.seat] ?? 0) + 1;
    }
    return on;
  }

  void _pick(int? seat) => Navigator.of(context).pop(ToSeat(seat, all: _all));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = widget.lines;
    final from = lines.first.seat;
    final together = lines.every((line) => line.seat == from);
    final theirs = withTheirSeat(widget.order, lines).length;
    final whose = from == null ? "the table's" : "seat $from's";
    final inHand = lines.length == 1 ? lines.single.item : dishes(lines.length);
    Widget place(int? seat, {bool fresh = false}) => _SeatTile(
      key: ValueKey(fresh ? 'to-seat:new' : 'to-seat:${seat ?? 'table'}'),
      label: seat == null ? 'Table' : 'Seat $seat',
      what: fresh
          ? 'New seat'
          : switch (_on[seat]) {
              null => seat == null ? 'For everyone' : 'No dishes yet',
              final n => dishes(n),
            },
      allergy: [
        for (final told in widget.order.allergies)
          if (told.seat == seat) told.words(widget.allergenNames),
      ].join(', '),
      here: !fresh && together && seat == from,
      onTap: () => _pick(seat),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // (room for the longer of the two questions: no seat moves as the chip is ticked)
              IndexedStack(
                index: _all ? 1 : 0,
                children: [
                  for (final what in [inHand, if (theirs > lines.length) '$whose ${dishes(theirs)}'])
                    Text('Move $what to', style: theme.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  place(null),
                  for (var seat = 1; seat <= widget.seats; seat++) place(seat),
                  place(widget.seats + 1, fresh: true),
                ],
              ),
              if (theirs > lines.length) ...[
                const SizedBox(height: 10),
                FilterChip(
                  key: const ValueKey('all-of-seat'),
                  selected: _all,
                  onSelected: (on) => setState(() => _all = on),
                  label: Text('All $theirs of $whose dishes'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SeatTile extends StatelessWidget {
  const _SeatTile({
    super.key,
    required this.label,
    required this.what,
    required this.allergy,
    required this.here,
    required this.onTap,
  });

  final String label;

  /// What is on the seat.
  final String what;

  /// The allergy noted for the seat, in words; empty for none.
  final String allergy;

  /// The dishes in hand are on this one.
  final bool here;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = here ? scheme.onPrimaryContainer : scheme.onSurface;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: here ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      fontFeatures: PosTheme.tabular,
    );
    return Semantics(
      selected: here,
      child: Material(
        color: here ? scheme.primaryContainer : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: here ? scheme.primary : scheme.outlineVariant, width: here ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 104, minHeight: 52, maxWidth: 220),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.titleSmall?.copyWith(color: ink, fontWeight: FontWeight.w700),
                  ),
                  Text(what, style: small),
                  if (allergy.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.warning_amber_rounded, size: 15, color: scheme.error, semanticLabel: 'allergy'),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            allergy,
                            style: small?.copyWith(color: scheme.error, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
