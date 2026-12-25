import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../enrolled_screens.dart';
import 'fold_away.dart';
import 'say.dart';

/// What the hub's refusal of a change to the screens means, in words for whoever asked.
String _refusal(ApiException err) {
  final words = err.detail?['message'] as String?;
  return switch (err.status) {
    401 => 'The PIN has run out. Go back and open Location again.',
    403 => words ?? 'Only a manager or an owner changes the screens.',
    404 || 405 when words == null => 'This hub is older than screen keys. Update it first.',
    409 => words ?? 'Not from this screen.',
    503 => 'This hub is the standby: it takes no change. Ask the other one.',
    null => 'The hub did not answer. Look whether it changed before trying again.',
    _ => words ?? err.message,
  };
}

/// Screens (docs/screens.md): the iPads and Macs the hub takes calls from. A manager enrolls each one on the
/// screen itself (Settings, This screen); the list here says which are enrolled, which the hub hears from
/// without a key, and takes a key back (a lost iPad, a screen that is gone). The switch at the top is the
/// location's rule: whether a screen without a key is turned away at all. Off while the screens are enrolled
/// one by one; on once the list is complete.
class ScreensScreen extends StatefulWidget {
  const ScreensScreen({
    super.key,
    required this.api,
    required this.token,
    required this.screens,
    this.onChanged,
    this.now,
  });

  final PosApi api;
  final String token;

  /// The list as the hub has it.
  final EnrolledScreens screens;

  /// Told the list after every change, so the row that led here says how it stands.
  final ValueChanged<EnrolledScreens>? onChanged;

  /// The time, for a test.
  final DateTime Function()? now;

  /// The time, for "today" and "4 minutes ago" on a screen's line. By the hub's clock
  /// ([PosTransport.nowMs]): the hub stamped when it last heard from each screen.
  DateTime get _now => now?.call() ?? DateTime.fromMillisecondsSinceEpoch(api.nowMs());

  @override
  State<ScreensScreen> createState() => _ScreensScreenState();
}

class _ScreensScreenState extends State<ScreensScreen> {
  late EnrolledScreens _screens = widget.screens;
  bool _busy = false;
  bool _showRevoked = false;

  Future<void> _reload({String? said}) async {
    try {
      final screens = await widget.api.enrolledScreens(widget.token);
      if (!mounted || screens == null) return;
      setState(() => _screens = screens);
      widget.onChanged?.call(screens);
    } on ApiException {
      // the change was made; the list stays as it was until the next look
    }
    if (said != null && mounted) {
      ScaffoldMessenger.of(context).say(SnackBar(content: Text(said)));
    }
  }

  Future<void> _revoke(EnrolledScreen screen) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('revoke-ask'),
        title: Text('Take back ${screen.name}\'s key?'),
        content: const Text(
          'That screen is turned away from its next call on, whatever it was doing. To use it again, a '
          'manager enrolls it afresh on the screen itself (Settings, This screen).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            key: const ValueKey('revoke-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Take it back'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.revokeScreen(widget.token, screen.screenId);
      await _reload(said: '${screen.name} is turned away from its next call on');
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).say(SnackBar(content: Text(_refusal(err))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rule(bool on) async {
    setState(() => _busy = true);
    try {
      await widget.api.saveScreensRule(widget.token, enrolledOnly: on);
      await _reload(
        said: on ? 'The hub takes calls from enrolled screens only now' : 'The hub takes calls from every screen again',
      );
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).say(SnackBar(content: Text(_refusal(err))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _encryptedRule(bool on) async {
    setState(() => _busy = true);
    try {
      await widget.api.saveEncryptedRule(widget.token, encryptedOnly: on);
      await _reload(
        said: on ? 'The hub takes calls over https only now' : 'The hub takes plain http from the screens again',
      );
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).say(SnackBar(content: Text(_refusal(err))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final now = widget._now;
    final live = _screens.live;
    final revoked = _screens.revoked;
    final canTurnOn = _screens.thisEnrolled;
    final encryptedHere = widget.api.settings.hubAuthority != null && widget.api.notTrusted.value == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Screens')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(
                'The iPads and Macs this hub takes calls from. Each is enrolled once, on the screen itself '
                '(Settings, This screen, with a manager PIN), and gets a key of its own. Take a key back here '
                'when a screen is lost or gone.',
                key: const ValueKey('screens-intro'),
                style: quiet,
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                key: const ValueKey('screens-rule'),
                value: _screens.enrolledOnly,
                onChanged: _busy || (!_screens.enrolledOnly && !canTurnOn) ? null : _rule,
                secondary: const Icon(Icons.verified_user_outlined),
                title: const Text('Enrolled screens only'),
                subtitle: Text(
                  _screens.enrolledOnly
                      ? 'A screen without a key is turned away. New screens are enrolled with a manager PIN.'
                      : canTurnOn
                      ? 'Off: every screen on the network is still let in. Turn on once every screen is enrolled.'
                      : 'Off. Enroll this screen first (Settings, This screen): the rule is turned on from an '
                            'enrolled screen, so it does not shut this one out.',
                  key: const ValueKey('screens-rule-line'),
                ),
              ),
              // The rule on plain http (docs/tls.md): live only on a screen that reaches the hub encrypted itself.
              if (_screens.servesTls)
                SwitchListTile(
                  key: const ValueKey('screens-encrypted-rule'),
                  value: _screens.encryptedOnly,
                  onChanged: _busy || (!_screens.encryptedOnly && !encryptedHere) ? null : _encryptedRule,
                  secondary: const Icon(Icons.lock_outline),
                  title: const Text('Encrypted only'),
                  subtitle: Text(
                    _screens.encryptedOnly
                        ? 'A screen that calls in plain http is turned away. Screens with a current app reach the '
                              'hub over https by themselves.'
                        : encryptedHere
                        ? 'Off: a screen with an older app still reaches the hub in plain http. Turn on once every '
                              'screen is updated.'
                        : 'Off. This screen does not reach the hub encrypted yet (Settings, This screen), so it '
                              'cannot turn this on without shutting itself out.',
                    key: const ValueKey('screens-encrypted-line'),
                  ),
                ),
              if (!_screens.kept)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'This hub has no secret of its own, so its keys do not outlast a restart (a laptop, not a hub).',
                    key: const ValueKey('screens-unkept'),
                    style: quiet?.copyWith(color: scheme.error),
                  ),
                ),
              const SizedBox(height: 16),
              Text('Enrolled', style: theme.textTheme.titleMedium),
              if (live.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('No screen is enrolled yet.', key: const ValueKey('screens-none'), style: quiet),
                ),
              for (final screen in live)
                ListTile(
                  key: ValueKey('screen:${screen.screenId}'),
                  leading: Icon(screen.thisScreen ? Icons.tablet_mac : Icons.tablet_outlined),
                  title: Text(screen.name),
                  subtitle: Text(screen.line(now), maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: screen.thisScreen
                      ? null
                      : TextButton(
                          key: ValueKey('revoke:${screen.screenId}'),
                          onPressed: _busy ? null : () => _revoke(screen),
                          child: const Text('Take back'),
                        ),
                ),
              if (_screens.unenrolled.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Heard from without a key', style: theme.textTheme.titleMedium),
                Text(
                  'Screens on the network that call the hub without a key. Enroll each on the screen itself, or '
                  'find out what it is.',
                  style: quiet,
                ),
                for (final name in _screens.unenrolled)
                  ListTile(
                    key: ValueKey('unenrolled:$name'),
                    leading: const Icon(Icons.help_outline),
                    title: Text(name),
                    subtitle: const Text('Not enrolled'),
                  ),
              ],
              if (revoked.isNotEmpty) ...[
                const SizedBox(height: 16),
                ListTile(
                  key: const ValueKey('screens-revoked-toggle'),
                  title: Text(
                    '${revoked.length} ${revoked.length == 1 ? 'key' : 'keys'} taken back',
                    style: theme.textTheme.titleSmall,
                  ),
                  trailing: FoldArrow(out: _showRevoked),
                  onTap: () => setState(() => _showRevoked = !_showRevoked),
                ),
                Unfold(
                  open: _showRevoked,
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final screen in revoked)
                        ListTile(
                          key: ValueKey('screen:${screen.screenId}'),
                          leading: const Icon(Icons.block_outlined),
                          title: Text(screen.name),
                          subtitle: Text(screen.line(now), maxLines: 3, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
