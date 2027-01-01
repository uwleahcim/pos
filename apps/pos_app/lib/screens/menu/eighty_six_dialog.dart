part of '../menu_panel.dart';

/// The 86 sheet for one dish: mark a size sold out or bring it back, or, where the hub keeps numbers, type
/// how many are left. With a number the dish stays on sale, every one sold takes it down, one taken off a
/// check gives it back, the hub marks the dish sold out at zero, and the number clears overnight.
class EightySixDialog extends StatefulWidget {
  const EightySixDialog({super.key, required this.api, required this.entry, this.by});
  final PosApi api;
  final MenuEntry entry;

  /// Who is setting it, by name, for the board.
  final String? by;

  @override
  State<EightySixDialog> createState() => _EightySixDialogState();
}

class _EightySixDialogState extends State<EightySixDialog> {
  late final Map<String, bool> _out = {for (final v in widget.entry.variants) v.variantId: !v.available};
  late final Map<String, int?> _left = {for (final v in widget.entry.variants) v.variantId: v.left};
  late final Map<String, TextEditingController> _number = {
    for (final v in widget.entry.variants) v.variantId: TextEditingController(text: v.left == null ? '' : '${v.left}'),
  };
  String? _error;

  @override
  void dispose() {
    for (final number in _number.values) {
      number.dispose();
    }
    super.dispose();
  }

  Future<void> _set(String variantId, bool out) async {
    try {
      await widget.api.set86(variantId, soldOut: out, by: widget.by);
      if (!mounted) return; // the sheet was closed while the hub was asked: the board has it, nothing here does
      setState(() {
        _out[variantId] = out;
        _left[variantId] = null; // sold out by hand, or back on sale: either way nobody is counting it now
        _number[variantId]!.clear();
        _error = null;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _error = notDone(err, 'it is as it was'));
    }
  }

  /// Puts the typed number on the size, or with [off] takes the number off and leaves the dish on sale.
  Future<void> _count(String variantId, {bool off = false}) async {
    final n = off ? null : int.tryParse(_number[variantId]!.text.trim());
    if (!off && (n == null || n < 1 || n > 999)) {
      setState(() => _error = 'Type how many are left, from 1 to 999.');
      return;
    }
    try {
      await widget.api.set86(variantId, soldOut: false, left: n, by: widget.by);
      if (!mounted) return;
      setState(() {
        _out[variantId] = false;
        _left[variantId] = n;
        if (off) _number[variantId]!.clear();
        _error = null;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _error = notDone(err, 'it is as it was'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sizes = widget.entry.variants.length > 1;
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text('86 ${widget.entry.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final v in widget.entry.variants) ...[
              SwitchListTile(
                key: ValueKey('out:${v.variantId}'),
                contentPadding: EdgeInsets.zero,
                title: Text(sizes ? v.name : 'Sold out'),
                subtitle: sizes ? const Text('Sold out') : null,
                value: _out[v.variantId] ?? false,
                onChanged: (out) => _set(v.variantId, out),
              ),
              if (v.counts)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  // on a phone the sheet is too narrow for all three: taking the number off goes underneath
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        // as wide as its label, which stands in the empty box
                        width: labelWide(context, 'Number left', least: 132),
                        child: TextField(
                          key: ValueKey('left:${v.variantId}'),
                          controller: _number[v.variantId],
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          decoration: const InputDecoration(labelText: 'Number left', isDense: true),
                          onSubmitted: (_) => _count(v.variantId),
                        ),
                      ),
                      FilledButton.tonal(
                        key: ValueKey('left-set:${v.variantId}'),
                        onPressed: () => _count(v.variantId),
                        child: const Text('Set'),
                      ),
                      if (_left[v.variantId] != null)
                        TextButton(
                          key: ValueKey('left-off:${v.variantId}'),
                          onPressed: () => _count(v.variantId, off: true),
                          child: const Text('No number'),
                        ),
                    ],
                  ),
                ),
            ],
            if (widget.entry.counts)
              Text(
                'With a number the dish stays on sale: every one sold takes it down, and at zero it is sold out. '
                'The number clears overnight.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    );
  }
}
