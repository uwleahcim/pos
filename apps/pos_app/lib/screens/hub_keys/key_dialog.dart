part of '../hub_keys_screen.dart';

/// A manager types one key. The dialog sends it to the hub itself, so that what the hub says about it (not
/// a key, a wrong id) shows here with everything typed still in the boxes. Pops with how the keys stand
/// once the hub took it.
class HubKeyDialog extends StatefulWidget {
  const HubKeyDialog({
    super.key,
    required this.api,
    required this.token,
    required this.was,
    required this.info,
    this.makeKey = makePushKey,
  });

  final PosApi api;
  final String token;

  /// The key as it stands: Apple's ids start from the ones in force, and so do the Twilio account's SID and
  /// what its texts are sent from.
  final HubKey was;
  final HubKeyInfo info;

  /// Makes a key for GloriaFood's pushes: that one key is the restaurant's own to make.
  final String Function() makeKey;

  @override
  State<HubKeyDialog> createState() => _HubKeyDialogState();
}

class _HubKeyDialogState extends State<HubKeyDialog> {
  final _key = TextEditingController();
  late final _keyId = TextEditingController(text: widget.was.shown['key_id'] ?? '');
  late final _teamId = TextEditingController(text: widget.was.shown['team_id'] ?? '');
  late final _bundleId = TextEditingController(text: widget.was.shown['bundle_id'] ?? '');
  late final _account = TextEditingController(text: widget.was.shown['account'] ?? '');
  late final _sender = TextEditingController(text: widget.was.shown['sender'] ?? '');
  late final _keySid = TextEditingController(text: widget.was.shown['key_sid'] ?? '');
  bool _hidden = true;
  bool _busy = false;
  bool _made = false; // the key in the box was made here, and is still to be copied
  bool _copied = false;
  String? _message;

  bool get _apple => widget.was.name == 'push_apple';
  bool get _push => widget.was.name == 'online_push';
  bool get _tunnel => widget.was.name == 'online_tunnel';
  bool get _texts => widget.was.name == 'texts';

  void _make() {
    setState(() {
      _key.text = widget.makeKey();
      _hidden = false;
      _made = true;
      _copied = false;
      _message = null;
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _key.text.trim()));
    if (mounted) setState(() => _copied = true);
  }

  @override
  void dispose() {
    _key.dispose();
    _keyId.dispose();
    _teamId.dispose();
    _bundleId.dispose();
    _account.dispose();
    _sender.dispose();
    _keySid.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text.trim();
    if (key.isEmpty) {
      setState(
        () => _message = _apple
            ? 'Paste the text of the .p8 file first.'
            : _tunnel
            ? 'Paste the token, or the command Cloudflare shows, first.'
            : _push
            ? 'Paste the key, or press Make one, first.'
            : _texts
            ? 'Paste the Auth Token first.'
            : 'Type or paste the key first.',
      );
      return;
    }
    if (_texts && (_account.text.trim().isEmpty || _sender.text.trim().isEmpty)) {
      setState(() => _message = 'Twilio needs the Account SID and the number the texts are sent from.');
      return;
    }
    if (_apple && (_keyId.text.trim().isEmpty || _teamId.text.trim().isEmpty)) {
      setState(() => _message = 'Apple\'s key needs its Key ID and the Team ID.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveHubKey(widget.token, widget.was.name, {
        'key': key,
        if (_apple) ...{
          'key_id': _keyId.text.trim().toUpperCase(),
          'team_id': _teamId.text.trim().toUpperCase(),
          'bundle_id': _bundleId.text.trim(),
        },
        if (_texts) ...{'account': _account.text.trim(), 'sender': _sender.text.trim(), 'key_sid': _keySid.text.trim()},
      });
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
    final ids = [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')), LengthLimitingTextInputFormatter(10)];
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(widget.info.title),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.info.where, key: const ValueKey('key-where'), style: quiet),
              const SizedBox(height: 10),
              if (_texts) ...[
                TextField(
                  key: const ValueKey('key-account'),
                  controller: _account,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Account SID',
                    helperText: 'It begins with AC',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_apple || _tunnel)
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  minLines: 3,
                  maxLines: 5,
                  style: theme.textTheme.bodySmall,
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    labelText: _tunnel ? "The token, or Cloudflare's command" : 'The text of the .p8 file',
                    alignLabelWithHint: true,
                    helperText: _tunnel
                        ? 'The token is one very long word that starts with eyJ'
                        : 'Open the file in a text editor, copy all of it, and paste it here',
                    helperMaxLines: 3,
                  ),
                )
              else
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  autofocus: !_texts,
                  obscureText: _hidden,
                  // a key that is shown is shown whole, over as many lines as it takes: one made here has to be
                  // read or copied before it is saved
                  minLines: 1,
                  maxLines: _hidden ? 1 : 6,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: _texts ? 'Auth Token' : 'The key',
                    suffixIcon: IconButton(
                      key: const ValueKey('key-show'),
                      tooltip: _hidden ? 'Show what is typed' : 'Hide what is typed',
                      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                ),
              if (_texts) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-sender'),
                  controller: _sender,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Send from',
                    hintText: '781 555 0100',
                    helperText: "A number of the Twilio account's that can text, or a Messaging Service's SID (MG…)",
                    helperMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-sid'),
                  controller: _keySid,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'API key SID (optional)',
                    helperText:
                        'Only with an API key in place of the Auth Token: its SID here (SK…), and its secret in the '
                        'Auth Token box',
                    helperMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'In the United States the phone companies deliver a business\'s texts only from a number that is '
                  "registered for them (A2P 10DLC, in Twilio's console under Messaging, Regulatory Compliance). "
                  'Until that is done Twilio takes a text and the phone company drops it.',
                  key: const ValueKey('key-texts-note'),
                  style: quiet,
                ),
              ],
              if (_push) ...[
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      key: const ValueKey('key-make'),
                      onPressed: _busy ? null : _make,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: Text(_made ? 'Make another' : 'Make one'),
                    ),
                    if (_made)
                      TextButton.icon(
                        key: const ValueKey('key-copy'),
                        onPressed: _busy ? null : _copy,
                        icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 18),
                        label: Text(_copied ? 'Copied' : 'Copy'),
                      ),
                  ],
                ),
                if (_made)
                  Text(
                    "Copy it now, for GloriaFood's admin. Once it is saved it is not shown again, to anybody.",
                    key: const ValueKey('key-made-note'),
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
              ],
              if (_apple) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-id'),
                  controller: _keyId,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: ids,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Key ID',
                    helperText: 'The ten letters and digits in the file\'s name',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-team'),
                  controller: _teamId,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: ids,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Team ID',
                    helperText: 'In the Apple developer account, under Membership details',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-bundle'),
                  controller: _bundleId,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Bundle ID',
                    helperText: 'Leave it empty unless the app was renamed at Apple',
                    helperMaxLines: 2,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                _texts
                    ? 'From then on every to-go order that has a phone number gets its texts through Twilio. The hub '
                          'is not restarted.'
                    : widget.was.set
                    ? 'It takes the place of the key in use now, at once. The hub is not restarted.'
                    : 'The hub uses it at once. The hub is not restarted.',
                style: quiet,
              ),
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
        FilledButton(key: const ValueKey('key-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
