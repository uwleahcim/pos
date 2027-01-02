part of '../hub_keys_screen.dart';

/// The page of the hub's keys as it is drawn: what a key typed here is, a card for each key the hub knows,
/// and GloriaFood's part with a card for each account.
mixin _HubKeysView on _HubKeysCore, _HubKeysAccounts, _HubKeysCard {
  /// GloriaFood's part of the page: a card for each of the restaurant's accounts there, and, on a hub that
  /// can hold several, the way to add another.
  List<Widget> _online(BuildContext context, HubKeyInfo info) {
    final theme = Theme.of(context);
    final accounts = _keys.accounts;
    final several = accounts.length > 1;
    final can = _keys.onlineAccounts != null; // a hub from before there could be several has the one key
    final said = _said[_accountsSaid];
    return [
      for (final account in accounts) ...[
        const SizedBox(height: 12),
        _card(
          context,
          account.key,
          several || account.name.isNotEmpty ? info.titled('GloriaFood · ${account.called}') : info,
          account: can ? account : null,
        ),
      ],
      if (can)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('account-add'),
                  onPressed: _busy != null ? null : _addAccount,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add another GloriaFood account'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'For a second website, or an account you only test with. Each has its own key.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              // several accounts and the first one still nameless: its orders would say no website
              if (several && accounts.first.name.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Text(
                    'The first account has no name yet. Tap the pencil on its card, so that its orders say which '
                    'website they came from too.',
                    key: const ValueKey('account-first-unnamed'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              if (said != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _saidLine(context, said, const ValueKey('accounts-said')),
                ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final known = [for (final name in hubKeyInfo.keys) ?_keys.named(name)];
    return Scaffold(
      appBar: AppBar(title: const OneLine('Keys and connections')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              Text(
                'The hub\'s keys for the services outside the restaurant. A key typed here is sealed on the '
                'hub and used at once. It is never shown again: only its last characters, to tell one key '
                'from another.',
                key: const ValueKey('keys-intro'),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (!_keys.kept)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'This hub has nowhere to keep a typed key: one typed now lasts until the hub restarts. '
                    'Update the hub (sudo hubctl update) and type it then.',
                    key: const ValueKey('keys-not-kept'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                  ),
                ),
              if (known.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_keys.summary, key: const ValueKey('keys-none')),
                ),
              for (final key in known)
                if (key.name == 'online')
                  ..._online(context, hubKeyInfo[key.name]!)
                else ...[
                  const SizedBox(height: 12),
                  _card(context, key, hubKeyInfo[key.name]!),
                ],
            ],
          ),
        ),
      ),
    );
  }
}
