part of '../menu_editor.dart';

/// A PIN for a session token (`/admin/session`): the menu editor, the quote times, Location. A manager's
/// or an owner's always; anyone else's when the location handed their role the [power] the session is for
/// (docs/roles.md). The hub decides; the box only says whose PIN it takes.
class ManagerPinDialog extends StatelessWidget {
  const ManagerPinDialog({
    super.key,
    required this.api,
    required this.device,
    this.action = 'Open the editor',
    this.what = 'edit the menu',
    this.power = 'menu',
    this.onPowers,
  });
  final PosApi api;
  final String device;
  final String action; // the button, where the location wants one pressed
  final String what; // "Only a manager can <what>"

  /// What the session is opened for: the hub refuses a PIN whose owner may not do it. Null for Location,
  /// which opens for anyone with something to do there.
  final String? power;

  /// Told what the PIN's owner may do, as the hub answered, before the box closes with the token; null from
  /// a hub older than the table, where only a manager gets a token.
  final ValueChanged<Set<String>?>? onPowers;

  @override
  Widget build(BuildContext context) => PinPrompt(
    api: api,
    title: api.powers.value.pinTitle(power),
    action: action,
    // Asks the hub for the session: the box closes with its token, or says why there is none.
    send: (pin) async {
      try {
        final session = await api.adminSession(device: device, pin: pin, power: power);
        onPowers?.call(session.powers);
        if (context.mounted) Navigator.of(context).pop(session.token);
        return null;
      } on ApiException catch (err) {
        final powers = api.powers.value;
        return switch (err.status) {
          401 => 'Wrong PIN',
          403 when power == null && powers.pinTitle(null) == 'PIN' => 'Nothing under Location is open to this PIN',
          403 => 'Only ${power == null ? 'a manager' : powers.whose(power!)} can $what',
          423 => tooManyTries(err),
          _ => whyNot(err),
        };
      }
    },
  );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.label});
  final String title;
  final String label;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.of(context).pop(_controller.text.trim()), child: const Text('Add')),
    ],
  );
}

class _PickDialog extends StatelessWidget {
  const _PickDialog({required this.title, required this.options});
  final String title;
  final Map<String, String> options;

  @override
  Widget build(BuildContext context) => SimpleDialog(
    title: Text(title),
    children: [for (final e in options.entries) PickRow(e.value, onPressed: () => Navigator.of(context).pop(e.key))],
  );
}

/// A pick from a long list (every dish on the menu), narrowed by typing.
class _SearchPickDialog extends StatefulWidget {
  const _SearchPickDialog({required this.title, required this.options});
  final String title;
  final Map<String, String> options;

  @override
  State<_SearchPickDialog> createState() => _SearchPickDialogState();
}

class _SearchPickDialogState extends State<_SearchPickDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final shown = [
      for (final e in widget.options.entries)
        if (q.isEmpty || e.value.toLowerCase().contains(q) || e.key.toLowerCase().contains(q)) e,
    ];
    return AlertDialog(
      scrollable: onItsSide(context),
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('dish-search'),
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search', isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FromTheTop(
                of: q.isEmpty ? null : q,
                child: shown.isEmpty
                    ? const MiddleWords(
                        key: ValueKey('dish-search-none'),
                        icon: Icons.search_off,
                        words: 'No dish has that in its name.',
                      )
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, i) => ListTile(
                          dense: true,
                          title: Text(shown[i].value),
                          onTap: () => Navigator.of(context).pop(shown[i].key),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}
