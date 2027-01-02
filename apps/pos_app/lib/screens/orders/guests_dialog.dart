part of '../orders_screen.dart';

/// Seats a party for a server: whose table it is and, where guests are counted, how many they are. Only
/// somebody who has to say whose table it is sees it: a host, and a manager who held a free table down.
/// Where the location counts no guests ([counted] off) it asks only whose table it is.
class _GuestsDialog extends StatefulWidget {
  const _GuestsDialog({
    required this.table,
    required this.plan,
    this.servers = const [],
    this.me,
    this.title,
    this.guests,
    this.onSayTurn,
    this.counted = true,
  });
  final TableSpot table;
  final FloorPlan plan;

  /// Whether the party is asked how many it is: the location's **Guests and seats** switch.
  final bool counted;

  /// How whoever seats the party says who is in tonight's turn for a table; null for somebody who gives no
  /// tables out. The turn itself comes with the [plan].
  final SayTurn? onSayTurn;

  /// How many the party is, when that is known already (a party off the waitlist); the table's seats when not.
  final int? guests;

  /// What the dialog is headed with when it is not a party walking in ("Seat Linda's tab at A5").
  final String? title;

  /// The people the table can be given to; none when whoever seats it takes it.
  final List<StaffMember> servers;

  /// Who is seating the party, as the staff list has them.
  final StaffMember? me;

  @override
  State<_GuestsDialog> createState() => _GuestsDialogState();
}

class _GuestsDialogState extends State<_GuestsDialog> {
  late int _guests = widget.guests ?? (widget.table.kind == 'counter' ? 1 : widget.table.seats);
  // A manager who serves starts on their own name; a host has to say whose table it is.
  late StaffMember? _server = widget.servers.where((s) => s.staffId == widget.me?.staffId).firstOrNull;
  // Tonight's turn for a table as the floor had it, and then as the hub answers a host who changes it here.
  late List<String> _turn = widget.plan.turn ?? const [];

  void _editTurn(SayTurn say) {
    showDialog<void>(
      context: context,
      builder: (_) => TurnDialog(
        servers: widget.servers,
        turn: _turn,
        onSay: say,
        onChanged: (turn) {
          if (mounted) setState(() => _turn = turn);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sayTurn = widget.plan.turn == null ? null : widget.onSayTurn; // a hub older than the turn keeps none
    return AlertDialog(
      title: Text(widget.title ?? 'Seat ${widget.table.label}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.counted) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'One guest fewer',
                      onPressed: _guests > 1 ? () => setState(() => _guests--) : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '$_guests guests',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: theme.textTheme.titleLarge?.copyWith(fontFeatures: PosTheme.tabular),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'One guest more',
                      onPressed: () => setState(() => _guests++),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                children: [
                  for (final preset in const [1, 2, 4, 6, 8])
                    ActionChip(
                      label: Text('$preset'),
                      visualDensity: VisualDensity.compact,
                      backgroundColor: _guests == preset ? scheme.primaryContainer : null,
                      onPressed: () => setState(() => _guests = preset),
                    ),
                ],
              ),
            ],
            if (widget.servers.isNotEmpty) ...[
              // under the guests; the first thing asked where the location counts none
              if (widget.counted) SizedBox(height: sayTurn == null ? 16 : 8),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text('Server', style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
                    if (sayTurn != null)
                      TextButton(
                        key: const ValueKey('turn-edit'),
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => _editTurn(sayTurn),
                        child: const Text("Tonight's turn"),
                      ),
                  ],
                ),
              ),
              SizedBox(height: sayTurn == null ? 8 : 0),
              Align(
                alignment: Alignment.centerLeft,
                child: ServerPicker(
                  servers: widget.servers,
                  plan: widget.plan,
                  picked: _server,
                  turn: _turn,
                  onPicked: (server) => setState(() => _server = server),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('seat'),
          // a host has to say whose table it is before the party is sat
          onPressed: widget.servers.isNotEmpty && _server == null
              ? null
              : () =>
                    Navigator.of(context)
                        .pop(Seating(widget.counted ? _guests : null, widget.servers.isEmpty ? null : _server)),
          child: const Text('Seat'),
        ),
      ],
    );
  }
}
