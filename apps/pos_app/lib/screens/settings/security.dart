part of '../settings_screen.dart';

/// This screen's own key and the hub's authority (docs/screens.md, docs/tls.md): what the hub makes of the
/// key, enrolling the screen behind a manager's PIN, forgetting the authority of a hub set up afresh, and the
/// two lines that say how each stands.
mixin _SettingsSecurity on _SettingsCore {
  ScreenStanding? _standing; // what the hub makes of this screen's key; null until it answers
  Unread? _noStanding; // it did not when it was asked last, and why: the card goes by what the device knows
  bool _enrolling = false;

  Future<void> _askStanding() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final standing = await api.screenStanding();
      if (!mounted) return;
      setState(() {
        _standing = standing;
        _noStanding = null;
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _noStanding = unread(err, 'What the hub makes of this screen'));
    }
  }

  /// Forgets the location's authority (docs/tls.md): for a hub set up afresh, whose certificate this screen no
  /// longer trusts. The screen reaches the hub in plain http again, and takes its authority again at once.
  Future<void> _forgetAuthority() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Forget the hub's authority?"),
        scrollable: true,
        content: const Text(
          'This screen then reaches the hub in plain http, and takes the authority the hub tells it next. Do this '
          "when the hub was set up afresh, and compare what Settings shows afterwards with sudo hubctl tls.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(
            key: const ValueKey('forget-authority-sure'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await widget.settings.forgetHubAuthority();
    widget.api?.notTrusted.value = null;
    if (mounted) setState(() {});
    unawaited(_askStanding());
  }

  /// A manager's PIN, typed here, enrolls this screen (docs/screens.md): the hub hands it a key of its own,
  /// kept on the device and sent with every call from now on. The device name is what the screen is enrolled
  /// under, so it has to be saved first.
  Future<void> _enroll() async {
    final api = widget.api;
    if (api == null || _enrolling) return;
    final device = widget.settings.device;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: api,
        device: device,
        action: widget.settings.enrolled ? 'Enroll again' : 'Enroll this screen',
        what: 'enroll a screen',
        power: null,
      ),
    );
    if (token == null || !mounted) return;
    setState(() => _enrolling = true);
    try {
      final made = await api.enrollScreen(token, device: device);
      await widget.settings.saveScreenKey(
        key: made.key,
        screenId: made.screenId,
        name: made.name ?? device,
        by: made.by,
        atMs: made.atMs,
      );
      api.enrollment.value = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .say(const SnackBar(content: Text('Enrolled: the hub knows this screen by its own key now')));
      unawaited(_askStanding());
    } on ApiException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).say(
        SnackBar(
          content: Text(switch (err.status) {
            403 => 'Only a manager or an owner enrolls a screen.',
            404 || 405 => 'This hub is older than screen keys. Update it first (sudo hubctl update).',
            503 => 'This hub is the standby: it enrolls nothing. Point the screen at the other one first.',
            _ => notDone(err, 'this screen is not enrolled'),
          }),
        ),
      );
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  /// The line under "Encrypted" (docs/tls.md): whether this screen reaches the hub over https, under which
  /// authority, and what is wrong when it cannot.
  String _tlsLine(String? notTrusted, DateTime? doubted) {
    final authority = widget.settings.hubAuthority;
    final standing = _standing;
    if (authority != null && notTrusted != null && doubted != null) {
      // The certificate is not good by this device's clock, and is the hub's nearly every time: forgetting
      // the authority would cure nothing (docs/tls.md, "A device with a wrong date").
      return 'The certificate at $notTrusted is not good at the date and time this device has, '
          '${deviceClockWords(doubted)}, so nothing is sent there. If that is wrong, set the date and time on '
          'this device: it reaches the hub again by itself. If it is right, the hub\'s own date is off.';
    }
    if (authority != null && notTrusted != null) {
      return 'The certificate at $notTrusted is not the hub\'s as this screen knows the location, so nothing is '
          'sent there. If the hub was set up afresh (a new secret), forget the authority here: the screen takes '
          'the hub\'s again.';
    }
    if (authority != null) {
      final rule = standing?.encryptedOnly ?? false ? ' The hub takes calls over https only.' : '';
      return 'This screen reaches the hub over https (port ${authority.port}), trusting the location\'s authority '
          'alone: ${inParts(authority.shortFingerprint)} On the hub, sudo hubctl tls shows the same.$rule';
    }
    if (standing != null && !standing.older && !standing.servesTls) {
      return 'Plain http: this hub serves no https (a hub with no secret of its own). sudo hubctl tls says why.';
    }
    return 'Plain http, for now: the screen takes the hub\'s authority the next time it asks the hub.';
  }

  /// The line under "This screen": enrolled, by whom and when, and the hub's rule; or why not.
  String _screenLine() {
    final settings = widget.settings;
    final standing = _standing;
    if (settings.device.isEmpty) return 'Give this screen a name and save it first; it is enrolled under that name.';
    if (standing?.older ?? false) return 'This hub is older than screen keys: update it (sudo hubctl update).';
    if (!settings.enrolled) {
      final rule = standing == null ? '' : ' ${standing.ruleLine}.';
      return 'Not enrolled: the hub knows this screen by its name alone.$rule';
    }
    final by = settings.screenBy.isEmpty ? '' : ' by ${settings.screenBy}';
    final at = settings.screenMs;
    final when = at == null ? '' : ' ${onDayGone(DateTime.fromMillisecondsSinceEpoch(at), DateTime.now())}';
    final key = standing?.key;
    final trouble = switch (key) {
      'unknown' => ' The hub does not know this key: enroll again.',
      'revoked' => ' A manager took this key back: enroll again.',
      'expired' => ' This key ran out, and this hub has no list to make it again from: enroll again.',
      _ => '',
    };
    final expires = settings.screenExpires;
    final good = key != 'ok' || expires == null
        ? ''
        : ' Key good until ${dayGone(expires, DateTime.now())}, '
              '${standing!.listed ? 'made again as the screen is used' : 'and this hub has no list to make it again from'}.';
    final rule = standing == null || key != 'ok' ? '' : ' ${standing.ruleLine}.';
    // on an iPhone or iPad, where the key is kept (docs/security.md, "What a backup of the device carries")
    final kept = switch (settings.keyInKeychain) {
      true => ' Its key is in this device\'s keychain, for this device alone.',
      false =>
        ' The keychain did not take its key: it is in the app\'s settings, which a backup of this device carries.',
      null => '',
    };
    return 'Enrolled as ${settings.screenName}$by$when.$kept$trouble$good$rule';
  }

  /// The idle lock: the minutes this screen may go untouched, as buttons; kept with Save.
  Widget _idleLockRow(ThemeData theme, ColorScheme scheme) {
    return Padding(
      key: const ValueKey('terminal:idle-lock'),
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.lock_clock_outlined, name: 'Lock this screen when idle'),
          const SizedBox(height: 6),
          Text(
            _lockMinutes == 0
                ? 'This screen never locks itself. Pick the minutes it may go untouched before it '
                      'asks who is there.'
                : 'After ${_lockMinutes == 1 ? '1 minute' : '$_lockMinutes minutes'} without a touch '
                      'this screen asks who is there (PIN, face or tag). Nothing is closed: an open '
                      'order is still there after signing in.',
            key: const ValueKey('lock-line'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final minutes in {0, ...Settings.lockChoices, _lockMinutes}.toList()..sort())
                ChoiceChip(
                  key: ValueKey('lock:$minutes'),
                  label: Text(minutes == 0 ? 'Never' : '$minutes min'),
                  selected: _lockMinutes == minutes,
                  onSelected: (_) => setState(() => _lockMinutes = minutes),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// A screen several people share: after a send, leaving the check signs out.
  Widget _signOutRow() {
    return KeyedSubtree(
      key: const ValueKey('terminal:sign-out-after-send'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SwitchListTile(
          key: const ValueKey('sign-out-after-send'),
          value: _signOutAfterSend,
          onChanged: (v) => setState(() => _signOutAfterSend = v),
          secondary: const Icon(Icons.logout),
          title: const Text('Back to sign-in after sending'),
          subtitle: Text(
            _signOutAfterSend
                ? 'Once dishes are sent from a check, leaving that check signs out, so the next person '
                      'signs in. For a screen several people share.'
                : 'Leaving a check goes back to the tables, still signed in. Turn on for a screen '
                      'several people share.',
          ),
        ),
      ),
    );
  }

  /// This screen's own key (docs/screens.md): enrolled with a manager PIN, typed here.
  Widget _thisScreenRow(ColorScheme scheme) {
    return RowWithButton(
      key: const ValueKey('terminal:this-screen'),
      leading: Icon(
        widget.settings.enrolled ? Icons.verified_user_outlined : Icons.shield_outlined,
        color: widget.settings.enrolled ? scheme.primary : null,
      ),
      title: Text(widget.settings.enrolled ? 'This screen is enrolled' : 'This screen is not enrolled'),
      says: AsksAgain(
        onAgain: _noStanding == null ? null : _askStanding,
        lost: _noStanding?.lost ?? false,
        child: UnbrokenText(_screenLine(), key: const ValueKey('screen-line')),
      ),
      top: true,
      tonal: true,
      button: widget.settings.enrolled ? 'Enroll again' : 'Enroll',
      buttonKey: const ValueKey('enroll'),
      onPressed: _enrolling || widget.settings.device.isEmpty || (_standing?.older ?? false) ? null : _enroll,
    );
  }

  /// How this screen reaches the hub: over https under the location's authority (docs/tls.md).
  Widget _encryptedRow(ColorScheme scheme) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.api!.notTrusted, widget.api!.clockDoubted]),
      builder: (context, _) {
        final notTrusted = widget.api!.notTrusted.value;
        final held = widget.settings.hubAuthority != null;
        return RowWithButton(
          key: const ValueKey('terminal:encrypted'),
          leading: Icon(
            held && notTrusted == null ? Icons.lock_outline : Icons.lock_open_outlined,
            color: held && notTrusted == null
                ? scheme.primary
                : notTrusted != null
                ? scheme.error
                : null,
          ),
          title: Text(held && notTrusted == null ? 'Encrypted' : 'Not encrypted'),
          says: Text(_tlsLine(notTrusted, widget.api!.clockDoubted.value), key: const ValueKey('tls-line')),
          top: true,
          button: held ? 'Forget' : null,
          buttonKey: const ValueKey('forget-authority'),
          onPressed: _forgetAuthority,
        );
      },
    );
  }
}
