part of '../settings_screen.dart';

/// What the device still needs allowed for calls with the screen off (Android), and the way to ask for it.
mixin _SettingsCalls on _SettingsCore {
  Map<String, bool> _readiness = const {};

  Future<void> _checkReadiness() async {
    final screen = widget.screen;
    if (screen == null) return;
    final found = await screen.readiness();
    if (mounted) setState(() => _readiness = found);
  }

  Future<void> _prepare() async {
    await widget.screen?.prepare();
    await _checkReadiness();
  }

  /// What Android still needs allowed for calls with the screen off, in words; null when all is allowed.
  String? get _missing {
    final missing = [
      if (_readiness['notifications'] == false) 'notifications',
      if (_readiness['fullScreen'] == false) 'full-screen alerts',
      if (_readiness['battery'] == false) 'running without battery limits',
    ];
    return missing.isEmpty ? null : missing.join(', ');
  }

  /// The phone's switch and the three things it registers with, and under them what this device
  /// still has to allow for a call to ring with the screen off.
  Widget _phoneRows(ThemeData theme, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 8, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _phoneOn,
            onChanged: (v) => setState(() => _phoneOn = v),
            secondary: const Icon(Icons.phone_in_talk_outlined),
            title: const Text('Phone'),
            subtitle: widget.phone == null
                ? const Text('Take the restaurant\'s calls in this app: ring, answer, mute, hang up')
                : ListenableBuilder(
                    listenable: widget.phone!,
                    builder: (context, _) => Text(phoneStatusLine(widget.phone!)),
                  ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _pbx,
            decoration: const InputDecoration(
              labelText: 'PBX address',
              helperText: 'The FreePBX host, e.g. freepbx.chinasky.org (port 8089 unless written as host:port)',
              prefixIcon: Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _extension,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Extension',
                    helperText: 'This terminal\'s own, e.g. 301',
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: _secret,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Secret', helperText: 'From the extension'),
                ),
              ),
            ],
          ),
          if (widget.push != null)
            ListenableBuilder(
              listenable: widget.push!,
              builder: (context, _) {
                final line = widget.push!.line;
                if (line == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    line,
                    key: const ValueKey('push-line'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                );
              },
            ),
          if (_missing != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'For calls and desk-phone pick-ups with the screen off, this device must allow: '
                    '$_missing.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _prepare,
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Allow'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
