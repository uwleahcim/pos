part of '../hub_keys_screen.dart';

/// An address to try a map service with.
class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _ask() {
    final address = _address.text.trim();
    if (address.isNotEmpty) Navigator.of(context).pop(address);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: const Text('Try it with an address'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('key-try-address'),
              controller: _address,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _ask(),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'An address nearby',
                hintText: 'Number, street and town',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'The hub asks this one service how far it is from the restaurant. It counts as one question of '
              'the day, and nothing is kept.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('key-try-ask'), onPressed: _ask, child: const Text('Ask')),
      ],
    );
  }
}
