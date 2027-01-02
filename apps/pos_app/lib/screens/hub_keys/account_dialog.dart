part of '../hub_keys_screen.dart';

/// One of the restaurant's accounts with GloriaFood, typed by a manager: a new one ([was] is null) with its
/// name, its key and whether it is for testing, or the name and the testing of one that is there. The
/// dialog sends it to the hub itself, so what the hub says of it shows here with everything still in the
/// boxes. Pops with how the keys stand once the hub took it.
class OnlineAccountDialog extends StatefulWidget {
  const OnlineAccountDialog({super.key, required this.api, required this.token, this.was});

  final PosApi api;
  final String token;

  /// The account that is changed; null to add one.
  final OnlineAccount? was;

  @override
  State<OnlineAccountDialog> createState() => _OnlineAccountDialogState();
}

class _OnlineAccountDialogState extends State<OnlineAccountDialog> {
  late final _name = TextEditingController(text: widget.was?.name ?? '');
  final _key = TextEditingController();
  late bool _test = widget.was?.test ?? false;
  bool _hidden = true;
  bool _busy = false;
  String? _message;

  bool get _adding => widget.was == null;

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final key = _key.text.trim();
    final was = widget.was;
    // the first account may go without a name: with one account nothing needs telling apart
    if (name.isEmpty && !(was?.isFirst ?? false)) {
      setState(() => _message = 'Give the account a name: it is how its orders are told from the others\'.');
      return;
    }
    if (_adding && key.isEmpty) {
      setState(() => _message = 'Type or paste the key first.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = was == null
          ? await widget.api.addOnlineAccount(widget.token, name: name, key: key, test: _test)
          : await widget.api.changeOnlineAccount(widget.token, was.id, name: name, test: _test);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = _refusal(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(_adding ? 'Add a GloriaFood account' : 'GloriaFood account'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8), // the first label stands above its box, and is not cut off
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('account-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(30)],
                onSubmitted: (_) => _busy || _adding ? null : _save(),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Name',
                  hintText: 'Sushi site',
                  helperText: 'Yours to choose. It is said on the account\'s orders and their tickets',
                ),
              ),
              if (_adding) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  obscureText: _hidden,
                  // a key that is shown is shown whole, over as many lines as it takes
                  minLines: 1,
                  maxLines: _hidden ? 1 : 6,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'The key',
                    helperText:
                        'In that account\'s GloriaFood admin: Others, Third party integrations, the key of the '
                        'integration Poll Accepted Order v2',
                    suffixIcon: Turns(
                      child: IconButton(
                        key: const ValueKey('key-show'),
                        tooltip: _hidden ? 'Show what is typed' : 'Hide what is typed',
                        icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _hidden = !_hidden),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              SwitchListTile(
                key: const ValueKey('account-test'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _test,
                onChanged: _busy ? null : (value) => setState(() => _test = value),
                title: const Text('For testing'),
                subtitle: const Text(
                  'Its orders go on the POS and print, with TEST ORDER, DO NOT MAKE on every ticket and screen. '
                  'Void them when you are done.',
                ),
              ),
              if (_adding) Text('The hub asks it at once, and every minute. The hub is not restarted.', style: quiet),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('key-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('key-save'),
          onPressed: _busy ? null : _save,
          child: Text(_adding ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
