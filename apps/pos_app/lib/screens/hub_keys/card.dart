part of '../hub_keys_screen.dart';

/// One key's card: how the key stands, its buttons, what the last try or change came to, and what the cards
/// of the way in, the Twilio account and Shipday say beyond their key.
mixin _HubKeysCard on _HubKeysCore, _HubKeysChanging, _HubKeysAccounts, _HubKeysTextsWay, _HubKeysTrying {
  /// One key's card. [account] is the account of GloriaFood's the key belongs to, on a hub that knows of
  /// accounts: its card can also be named, marked for testing and, but for the first, taken away whole.
  Widget _card(BuildContext context, HubKey key, HubKeyInfo info, {OnlineAccount? account}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final busy = _busy == key.name;
    final said = _said[key.name];
    // a further account goes with its key: there is no hub's file behind it to fall back on
    final whole = account != null && !account.isFirst;
    return Card(
      key: ValueKey('key-${key.name}'),
      margin: EdgeInsets.zero,
      child: Padding(
        // an account's card has a pencil at the end of its title, which is taller than the title: the room
        // for it comes out of the card's own edge, so the title stands where every card's does
        padding: EdgeInsets.fromLTRB(16, account != null ? 4 : 12, account != null ? 8 : 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: account != null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: account != null ? 0 : 2, right: 8),
                  child: Icon(
                    key.set ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20,
                    color: key.set ? scheme.primary : scheme.outline,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: account != null ? 8 : 0),
                    // what it is for goes under a title that needs the line for itself: beside it on a phone, a word
                    // of the title was broken in the middle
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(info.title, style: theme.textTheme.titleMedium),
                        if (account != null && account.test)
                          Container(
                            key: ValueKey('account-${account.id}-test'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.inverseSurface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'For testing',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onInverseSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // its name and whether it is for testing: at the title it changes, and off the row of
                // buttons, which a fourth one would push onto a second line on a phone
                if (account != null)
                  IconButton(
                    key: ValueKey('account-${account.id}-edit'),
                    tooltip: 'Name, and whether it is for testing',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    iconSize: 20,
                    onPressed: _busy != null ? null : () => _editAccount(account),
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
            if (account == null) const SizedBox(height: 4),
            UnbrokenText(
              key.words(widget.clock()),
              key: ValueKey('key-${key.name}-state'),
              style: theme.textTheme.bodyMedium?.copyWith(color: key.unreadable ? scheme.error : null),
            ),
            ..._wayInLines(context, key),
            ..._textsLines(context, key),
            ..._shipdayLines(context, key),
            const SizedBox(height: 4),
            Text(
              [
                info.about,
                if (!key.set) info.without,
                if (account != null && account.test) 'Its orders say TEST ORDER on every ticket and screen.',
              ].join(' '),
              style: quiet,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  key: ValueKey('key-${key.name}-type'),
                  onPressed: _busy != null ? null : () => _type(key, info),
                  child: Text(
                    key.set
                        ? 'Replace'
                        : key.name == 'online_tunnel'
                        ? 'Paste the token'
                        : key.name == 'texts'
                        ? 'Type the account'
                        : 'Type the key',
                  ),
                ),
                if (key.set)
                  OutlinedButton(
                    key: ValueKey('key-${key.name}-try'),
                    onPressed: _busy != null ? null : () => _try(key, account),
                    child: const Text('Try it'),
                  ),
                if (key.set || key.unreadable || whole)
                  TextButton(
                    key: ValueKey('key-${key.name}-remove'),
                    onPressed: _busy != null ? null : () => whole ? _removeAccount(account) : _remove(key, info),
                    child: const Text('Remove'),
                  ),
                if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            if (said != null) _saidLine(context, said, ValueKey('key-${key.name}-said')),
            ..._textsWayLines(context, key),
          ],
        ),
      ),
    );
  }

  /// Under the Twilio account's own lines and buttons: Twilio's way in (docs/text-inbox.md, "Instant
  /// delivery and pictures"). How it stands, the address for Twilio's console with its middle left out, and
  /// the buttons to turn it on, copy the address, try it, and read how it is set up. Only on a hub that
  /// knows of it and has a Twilio account in force.
  List<Widget> _textsWayLines(BuildContext context, HubKey key) {
    final way = _keys.textsWay;
    if (key.name != 'texts' || !key.set || way == null || !(_keys.texts?.on ?? false)) return const [];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final busy = _busy == _waySaid;
    final said = _said[_waySaid];
    return [
      const SizedBox(height: 10),
      Divider(height: 1, color: scheme.outlineVariant),
      const SizedBox(height: 10),
      Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(
              way.ready ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 18,
              color: way.ready ? scheme.primary : scheme.outline,
            ),
          ),
          Expanded(child: Text('Instant delivery and pictures', style: theme.textTheme.titleSmall)),
        ],
      ),
      const SizedBox(height: 2),
      UnbrokenText(
        way.words(widget.clock()),
        key: const ValueKey('texts-way-state'),
        style: theme.textTheme.bodyMedium,
      ),
      if (way.on && way.door == false)
        Text(
          'The hub could not tell its push door of the address, so the door turns Twilio away. Update the hub '
          '(sudo hubctl update).',
          key: const ValueKey('texts-way-door'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
        ),
      if (way.ready)
        Text('For Twilio: ${way.shown}', key: const ValueKey('texts-way-url'), style: theme.textTheme.bodyMedium),
      const SizedBox(height: 4),
      Text(
        "With it a customer's text shows the moment it comes, a text you sent says Delivered by itself, and a "
        'text can carry pictures. Twilio reaches the hub through the Cloudflare Tunnel on this page.',
        style: quiet,
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (!way.on)
            FilledButton.tonal(
              key: const ValueKey('texts-way-on'),
              onPressed: _busy != null ? null : _turnOnWay,
              child: const Text('Turn on'),
            ),
          if (way.ready)
            FilledButton.tonalIcon(
              key: const ValueKey('texts-way-copy'),
              onPressed: _busy != null ? null : _copyWay,
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Copy the address'),
            ),
          if (way.on)
            OutlinedButton(
              key: const ValueKey('texts-way-try'),
              onPressed: _busy != null ? null : _tryWay,
              child: const Text('Try it'),
            ),
          TextButton(key: const ValueKey('texts-way-how'), onPressed: _howWay, child: const Text('How to set it up')),
          if (way.on)
            PopupMenuButton<String>(
              key: const ValueKey('texts-way-more'),
              tooltip: 'More',
              enabled: _busy == null,
              onSelected: (picked) => picked == 'again' ? _turnOnWay(again: true) : _turnOffWay(),
              itemBuilder: (context) => const [
                PopupMenuItem(key: ValueKey('texts-way-again'), value: 'again', child: Text('Make a new address')),
                PopupMenuItem(key: ValueKey('texts-way-off'), value: 'off', child: Text('Turn off')),
              ],
            ),
          if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ],
      ),
      if (said != null) _saidLine(context, said, const ValueKey('texts-way-said')),
    ];
  }

  /// What the two cards of the way in say beyond their key: the tunnel's, whether it has reached Cloudflare;
  /// the key for pushes', the address that goes into GloriaFood's admin once one is known, and a door that
  /// could not be told its key.
  List<Widget> _wayInLines(BuildContext context, HubKey key) {
    final way = _keys.wayIn;
    if (way == null || !key.set) return const [];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (key.name == 'online_tunnel') {
      final tunnel = way.tunnel;
      return [
        const SizedBox(height: 2),
        UnbrokenText(
          tunnel.words(widget.clock()),
          key: const ValueKey('tunnel-state'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: tunnel.bad ? scheme.error : null,
            fontWeight: tunnel.connected || tunnel.bad ? FontWeight.w600 : null,
          ),
        ),
      ];
    }
    if (key.name != 'online_push') return const [];
    final endpoint = way.endpoint;
    return [
      if (way.door == false) ...[
        const SizedBox(height: 2),
        Text(
          'The hub could not tell the push door its key, so the door goes by the old one. Update the hub (sudo '
          'hubctl update).',
          key: const ValueKey('door-not-told'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
        ),
      ],
      if (endpoint != null)
        Row(
          children: [
            Expanded(
              child: Text(
                'GloriaFood sends to $endpoint',
                key: const ValueKey('way-in-endpoint'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('way-in-copy'),
              tooltip: 'Copy the address',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              iconSize: 18,
              onPressed: () => Clipboard.setData(ClipboardData(text: endpoint)),
              icon: const Icon(Icons.copy_outlined),
            ),
          ],
        ),
    ];
  }

  /// What the card of the Twilio account says beyond its key: how many texts went out in the last day,
  /// and the last one that did not go, with why. Nothing of a customer's is in it.
  List<Widget> _textsLines(BuildContext context, HubKey key) {
    final texts = _keys.texts;
    if (key.name != 'texts' || !key.set || texts == null || !texts.on) return const [];
    final theme = Theme.of(context);
    final failed = texts.failedWords;
    return [
      const SizedBox(height: 2),
      Text(texts.dayWords, key: const ValueKey('texts-day'), style: theme.textTheme.bodyMedium),
      if (failed != null)
        Text(
          failed,
          key: const ValueKey('texts-failed'),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
        ),
    ];
  }

  /// What the card of Shipday's key says beyond the key: when Shipday last answered and how much it
  /// listed, or why it does not answer, and what the account's plan leaves out. No order and no customer.
  List<Widget> _shipdayLines(BuildContext context, HubKey key) {
    final shipday = _keys.shipday;
    if (key.name != 'shipday' || !key.set || shipday == null || !shipday.on) return const [];
    final theme = Theme.of(context);
    final words = shipday.words;
    final plan = shipday.planWords;
    return [
      if (words != null) ...[
        const SizedBox(height: 2),
        UnbrokenText(
          words,
          key: const ValueKey('shipday-state'),
          style: theme.textTheme.bodyMedium?.copyWith(color: shipday.trouble != null ? theme.colorScheme.error : null),
        ),
      ],
      if (plan != null) Text(plan, key: const ValueKey('shipday-plan'), style: theme.textTheme.bodyMedium),
    ];
  }

  /// What a try or a change came to, under the buttons it belongs to.
  Widget _saidLine(BuildContext context, _Said said, Key key) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 6),
            child: Icon(
              said.bad ? Icons.error_outline : Icons.check,
              size: 16,
              color: said.bad ? scheme.error : scheme.onSurface,
            ),
          ),
          Expanded(
            child: Text(
              said.words,
              key: key,
              style: theme.textTheme.bodySmall?.copyWith(
                color: said.bad ? scheme.error : scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
