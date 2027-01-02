part of '../hub_keys_screen.dart';

/// A mobile number to try the texts with: the manager's own.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog();

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  final _number = TextEditingController();

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _send() {
    final number = _number.text.trim();
    if (number.isNotEmpty) Navigator.of(context).pop(number);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: const Text('Try it with a text'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8), // the first label stands above its box, and is not cut off
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('key-try-number'),
                controller: _number,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.phone,
                inputFormatters: [LengthLimitingTextInputFormatter(24)],
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'A mobile number',
                  hintText: 'With its area code',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'The hub sends one text to this number through your Twilio account, and waits a few seconds to '
                'hear whether it arrived. Twilio bills it like any text. The number is kept nowhere.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('key-try-send'), onPressed: _send, child: const Text('Send')),
      ],
    );
  }
}
