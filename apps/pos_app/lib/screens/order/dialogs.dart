part of '../order_screen.dart';

/// How many of a dish, typed. Zero takes the line off.
class _QtyDialog extends StatefulWidget {
  const _QtyDialog({required this.name, required this.qty});

  final String name;
  final int qty;

  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _text = TextEditingController(text: '${widget.qty}')
    ..selection = TextSelection(baseOffset: 0, extentOffset: '${widget.qty}'.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  int? get _qty {
    final qty = int.tryParse(_text.text.trim());
    return qty == null || qty < 0 || qty > 999 ? null : qty;
  }

  void _done() {
    final qty = _qty;
    if (qty != null) Navigator.of(context).pop(qty);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: Text('How many ${widget.name}?'),
      content: TextField(
        key: const ValueKey('qty-field'),
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(helperText: '0 takes it off the check'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _qty == null ? null : _done, child: const Text('Set')),
      ],
    );
  }
}

/// What a bag of a to-go order is called (docs/bags.md): "Mom", "Office". Optional, a line of at most
/// [bagNameMax] letters. Save hands the name back; "No name" hands back nothing, which takes the name off.
class _BagNameDialog extends StatefulWidget {
  const _BagNameDialog({required this.bag, required this.name});

  final int bag;
  final String name;

  @override
  State<_BagNameDialog> createState() => _BagNameDialogState();
}

class _BagNameDialogState extends State<_BagNameDialog> {
  late final _text = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_text.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: Text('Name bag ${widget.bag}'),
      content: TextField(
        key: const ValueKey('bag-name-field'),
        controller: _text,
        autofocus: true,
        maxLength: bagNameMax,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          hintText: 'Mom, Office',
          helperText: 'Prints on the tickets and on the bag\'s label',
          helperMaxLines: 2,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (widget.name.isNotEmpty)
          TextButton(
            key: const ValueKey('bag-name-clear'),
            onPressed: () => Navigator.of(context).pop(''),
            child: const Text('No name'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('bag-name-save'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
