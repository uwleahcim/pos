part of '../texts_screen.dart';

/// **New text**: the number a conversation is to be opened with, and the name where it is known.
class _NewTextDialog extends StatefulWidget {
  const _NewTextDialog({this.numbers});

  /// The numbers the hub knows that what is typed could become (docs/customers.md, "A list of numbers
  /// while typing"); null where there is no list to ask for.
  final PhoneSource? numbers;

  @override
  State<_NewTextDialog> createState() => _NewTextDialogState();
}

class _NewTextDialogState extends State<_NewTextDialog> {
  final _number = TextEditingController();
  final _name = TextEditingController();
  // the name of the guest at the number goes into an empty name box
  late final _named = NameFromNumber(_name);

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final phone = textNumber(_number.text);
    if (phone != null) Navigator.of(context).pop((phone, _name.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final phone = textNumber(_number.text);
    final typed = _number.text.trim().isNotEmpty;
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: const Text('New text'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhoneBox(
              fieldKey: const ValueKey('text-new-number'),
              controller: _number,
              source: widget.numbers,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _done(),
              onPicked: _named.take,
              onKnown: _named.take,
              decoration: InputDecoration(
                labelText: "The customer's mobile number",
                hintText: '781 555 0142',
                // (the line is there from the start: the name's box does not move as the number is typed)
                helperText: ' ',
                errorText: typed && phone == null ? 'Ten digits, like 781 555 0142' : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('text-new-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _done(),
              decoration: const InputDecoration(labelText: 'Their name (if you know it)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('text-new-open'),
          onPressed: phone == null ? null : _done,
          child: const Text('Open'),
        ),
      ],
    );
  }
}
