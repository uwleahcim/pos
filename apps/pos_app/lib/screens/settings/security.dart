part of '../settings_screen.dart';

/// This screen's own key and the hub's authority (docs/screens.md, docs/tls.md): what the hub makes of the
/// key, enrolling the screen behind a manager's PIN, forgetting the authority of a hub set up afresh, and the
/// two lines that say how each stands.
mixin _SettingsSecurity on _SettingsCore {
  ScreenStanding? _standing; // what the hub makes of this screen's key; null until it answers
  bool _enrolling = false;

  Future<void> _askStanding() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final standing = await api.screenStanding();
      if (mounted) setState(() => _standing = standing);
    } on ApiException {
      // the card says the hub has not answered
    }
  }

  /// Forgets the location's authority (docs/tls.md): for a hub set up afresh, whose certificate this screen no
  /// longer trusts. The screen reaches the hub in plain http again, and takes its authority again at once.
  Future<void> _forgetAuthority() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Forget the hub's authority?"),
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
        key: made['token'] as String,
        screenId: made['screen_id'] as String? ?? '',
        name: made['name'] as String? ?? device,
        by: made['enrolled_by'] as String? ?? '',
        atMs: (made['enrolled_ms'] as num?)?.toInt(),
      );
      api.enrollment.value = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Enrolled: the hub knows this screen by its own key now')));
      unawaited(_askStanding());
    } on ApiException catch (err) {
      if (!mounted) return;
      final words = err.detail?['message'] as String?;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (err.status) {
            403 => 'Only a manager or an owner enrolls a screen.',
            404 || 405 => 'This hub is older than screen keys. Update it first (sudo hubctl update).',
            503 => 'This hub is the standby: it enrolls nothing. Point the screen at the other one first.',
            _ => words ?? err.message,
          }),
        ),
      );
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  /// The line under "Encrypted" (docs/tls.md): whether this screen reaches the hub over https, under which
  /// authority, and what is wrong when it cannot.
  String _tlsLine(String? notTrusted) {
    final authority = widget.settings.hubAuthority;
    final standing = _standing;
    if (authority != null && notTrusted != null) {
      return 'The certificate at $notTrusted is not the hub\'s as this screen knows the location, so nothing is '
          'sent there. If the hub was set up afresh (a new secret), forget the authority here: the screen takes '
          'the hub\'s again.';
    }
    if (authority != null) {
      final rule = standing?.encryptedOnly ?? false ? ' The hub takes calls over https only.' : '';
      return 'This screen reaches the hub over https (port ${authority.port}), trusting the location\'s authority '
          'alone: ${authority.shortFingerprint}. sudo hubctl tls on the hub shows the same.$rule';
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
    final when = at == null ? '' : ' ${keyDay(DateTime.fromMillisecondsSinceEpoch(at), DateTime.now())}';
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
        : ' Key good until ${keyDay(expires, DateTime.now())}, '
              '${standing!.listed ? 'made again as the screen is used' : 'and this hub has no list to make it again from'}.';
    final rule = standing == null || key != 'ok' ? '' : ' ${standing.ruleLine}.';
    return 'Enrolled as ${settings.screenName}$by$when.$trouble$good$rule';
  }
}
