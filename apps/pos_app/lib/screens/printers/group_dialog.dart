part of '../printers_screen.dart';

/// Which of a printer's stations print together on one ticket: a button for each station it could be, lit
/// for the ones picked. Two or more make a group; it pops with them, or with nothing when closed.
class _GroupDialog extends StatefulWidget {
  const _GroupDialog({required this.stations, required this.picked, required this.nameOf});

  final List<String> stations;
  final List<String> picked;
  final String Function(String code) nameOf;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final Set<String> _picked = {...widget.picked};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final together = [
      for (final code in widget.stations)
        if (_picked.contains(code)) code,
    ];
    return AlertDialog(
      title: const Text('Print together'),
      scrollable: true, // a printer can have a dozen stations
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Two or more stations picked share one ticket, headed with all their names. '
              'The rest keep a ticket each.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final code in widget.stations)
                  FilterChip(
                    key: ValueKey('group-station:$code'),
                    label: Text(widget.nameOf(code)),
                    selected: _picked.contains(code),
                    onSelected: (on) => setState(() => on ? _picked.add(code) : _picked.remove(code)),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('group-save'),
          // one station is no group: the bin on the group's chip takes a group apart
          onPressed: together.length < 2 ? null : () => Navigator.of(context).pop(together),
          child: const Text('Group'),
        ),
      ],
    );
  }
}
