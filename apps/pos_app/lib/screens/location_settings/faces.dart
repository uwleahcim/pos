part of '../location_settings_screen.dart';

/// How wide the hands-free rows are, at the least, for the list of times to stand beside its words: on a phone it
/// would leave them ten short lines.
const _awayBeside = 440.0;

/// Face sign-in and the hands-free switching between people: the location's switches (they wait for the
/// screen's Save), how the hub stands with faces, and each staff member's enrollment and tag, which are
/// kept the moment they are made.
mixin _LocationFaces on _LocationSettingsCore, _LocationAsking {
  FaceStatus? _faceStatus; // how the hub stands with face sign-in; null until it answers (an older hub does not)
  List<StaffEntry> _staff = [];
  String? _faceMessage;

  Future<void> _giveTag(StaffEntry staff) async {
    final ends = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TagEnrollDialog(
        api: widget.api,
        token: widget.token,
        staff: staff,
        device: widget.device ?? '',
        reader: widget.tags,
      ),
    );
    if (!mounted) return;
    await _ask(_Ask.faces);
    if (!mounted || ends == null) return;
    ScaffoldMessenger.of(context).say(SnackBar(content: Text('${staff.name}: tag ${endingIn(ends)} kept')));
  }

  Future<void> _forgetTag(StaffEntry staff) async {
    setState(() => _faceMessage = null);
    try {
      await widget.api.forgetTag(widget.token, staff.staffId);
      if (!mounted) return;
      await _ask(_Ask.faces);
      if (!mounted) return;
      ScaffoldMessenger.of(context).say(SnackBar(content: Text('${staff.name}\'s tag forgotten')));
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceMessage = notDone(err, 'nothing was changed'));
    }
  }

  Future<void> _enroll(StaffEntry staff) async {
    final camera = widget.camera;
    if (camera == null) return;
    final views = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FaceEnrollDialog(
        api: widget.api,
        token: widget.token,
        staff: staff,
        camera: camera,
        device: widget.device ?? '',
      ),
    );
    if (!mounted) return;
    await _ask(_Ask.faces);
    if (!mounted || views == null) return;
    ScaffoldMessenger.of(context).say(
      SnackBar(
        content: Text(views > 0 ? '${staff.name}: $views views enrolled' : 'Nothing enrolled for ${staff.name}'),
      ),
    );
  }

  Future<void> _forget(StaffEntry staff) async {
    setState(() => _faceMessage = null);
    try {
      await widget.api.forgetFace(widget.token, staff.staffId);
      if (!mounted) return;
      await _ask(_Ask.faces);
      if (!mounted) return;
      ScaffoldMessenger.of(context).say(SnackBar(content: Text('${staff.name} signs in by PIN now')));
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceMessage = notDone(err, 'nothing was changed'));
    }
  }

  /// One line under a staff member's name: their role and how their face stands.
  String _staffLine(StaffEntry staff) {
    final role = staff.role.isEmpty ? '' : '${staff.role[0].toUpperCase()}${staff.role.substring(1)} · ';
    final tag = staff.hasTag ? ' · tag ${endingIn(staff.tagEnds!)}' : '';
    if (staff.enrolled) {
      final at = staff.updatedAt;
      final now = DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs());
      final when = at == null ? '' : ' ${onDayGone(at, now)}';
      return '${role}Enrolled$when · ${staff.samples} views$tag';
    }
    if (staff.stale > 0) return '${role}Enrolled with an older model: enroll again$tag';
    return '${role}Not enrolled: signs in by ${staff.hasTag ? 'tag or PIN' : 'PIN'}$tag';
  }

  /// Face sign-in: the location's switch, how the hub stands, and each staff member's enrollment.
  Widget _facesRows(BuildContext context) {
    const key = 'faces-enabled', icon = Icons.face_outlined, title = 'Sign in by face';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEnroll = widget.camera != null && widget.camera is! NoCamera;
    final status = _faceStatus;
    if (status == null) return _without(_Ask.faces, key: key, icon: icon, title: title);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const ValueKey(key),
            value: _faceDraft ?? _faceEnabled,
            onChanged: _saving ? null : (on) => setState(() => _faceDraft = on),
            secondary: const Icon(icon),
            title: const Text(title),
            subtitle: Text(status.line),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 0, ExpressiveCardGroup.side, 4),
            child: Text(
              'Enroll each person here: they look at this screen\'s camera and turn their head a little, and the hub '
              'keeps five views as templates (numbers, never pictures). The sign-in screen then recognizes them; '
              'the PIN always works too. Get each person\'s consent first.'
              '${canEnroll ? '' : ' This screen has no camera: enroll from one that has.'}',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          for (final staff in _staff)
            Builder(
              builder: (context) {
                final narrow = MediaQuery.sizeOf(context).width < 460;
                final actions = <Widget>[
                  TextButton.icon(
                    key: ValueKey('enroll:${staff.staffId}'),
                    onPressed: canEnroll && status.ready ? () => _enroll(staff) : null,
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: Text(staff.enrolled || staff.stale > 0 ? 'Enroll again' : 'Enroll'),
                  ),
                  if (staff.enrolled || staff.stale > 0)
                    IconButton(
                      key: ValueKey('forget:${staff.staffId}'),
                      tooltip: 'Forget the face',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _forget(staff),
                    ),
                  IconButton(
                    key: ValueKey('tag:${staff.staffId}'),
                    tooltip: staff.hasTag ? 'Another tag' : 'Give a tag',
                    icon: Icon(Icons.nfc, color: staff.hasTag ? scheme.primary : null),
                    onPressed: () => _giveTag(staff),
                  ),
                  if (staff.hasTag)
                    IconButton(
                      key: ValueKey('forget-tag:${staff.staffId}'),
                      tooltip: 'Forget the tag',
                      icon: const Icon(Icons.nfc_outlined),
                      onPressed: () => _forgetTag(staff),
                    ),
                ];
                return ListTile(
                  key: ValueKey('staff:${staff.staffId}'),
                  dense: !narrow,
                  iconColor: scheme.onSurfaceVariant, // (a tag in the accent color is a tag somebody has)
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: staff.enrolled ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                    child: Text(staff.name.isEmpty ? '?' : staff.name[0].toUpperCase()),
                  ),
                  title: Text(staff.name),
                  subtitle: narrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            UnbrokenText(_staffLine(staff)),
                            const SizedBox(height: 4),
                            Wrap(spacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
                          ],
                        )
                      : UnbrokenText(_staffLine(staff)),
                  trailing: narrow ? null : Row(mainAxisSize: MainAxisSize.min, children: actions),
                );
              },
            ),
          if (_faceMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 6, ExpressiveCardGroup.side, 8),
              child: Text(_faceMessage!, style: TextStyle(color: scheme.error)),
            ),
        ],
      ),
    );
  }

  /// Hands-free switching: whether a face or tag seen while someone is signed in makes the screen theirs,
  /// and how long the camera may miss the signed-in person before the screen signs them out.
  Widget _handsFreeRows(BuildContext context) {
    const key = 'hands-free-switch', icon = Icons.swap_horiz, title = 'Switch to whoever steps up';
    final setting = _handsFreeDraft ?? _handsFree;
    if (setting == null) return _without(_Ask.handsFree, key: key, icon: icon, title: title);
    void set(HandsFree next) => setState(() => _handsFreeDraft = next);
    const aways = [
      (0, 'Never'),
      (30, '30 seconds'),
      (60, '1 minute'),
      (120, '2 minutes'),
      (300, '5 minutes'),
      (600, '10 minutes'),
    ];
    final away = setting.awaySeconds;
    final choices = aways.any((a) => a.$1 == away) ? aways : [...aways, (away, '$away seconds')];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const ValueKey(key),
            value: setting.switching,
            onChanged: _saving ? null : (on) => set(setting.copyWith(switching: on)),
            secondary: const Icon(icon),
            title: const Text(title),
            subtitle: const Text(
              'A face the camera knows, or a tag held to the reader, makes the screen that person\'s at once; '
              'an open order stays open and each dish they add is theirs. Off: only the sign-in screen '
              'signs people in.',
            ),
          ),
          // The list stands beside its words where they keep room to be read, and under them where they
          // would not (a small phone, large type): beside them there it left the words a few letters
          // across. Under them it is as wide as they are (docs/how-much-fits.md, "A list that is picked
          // from").
          LayoutBuilder(
            builder: (context, box) {
              final beside = box.maxWidth >= MediaQuery.textScalerOf(context).scale(_awayBeside);
              final list = DropdownButton<int>(
                key: const ValueKey('hands-free-away'),
                value: away,
                isExpanded: !beside,
                onChanged: _saving
                    ? null
                    : (seconds) {
                        if (seconds != null) set(setting.copyWith(awaySeconds: seconds));
                      },
                items: [
                  for (final (seconds, label) in choices)
                    DropdownMenuItem(
                      value: seconds,
                      child: Text(label, overflow: TextOverflow.ellipsis),
                    ),
                ],
              );
              const words = Text('Sign out when the camera has not seen the person for');
              const more = Text(
                'Once the camera has recognized the person at the screen; someone it does not know (not enrolled, '
                'or the switch off) stays until they sign out.',
              );
              return ListTile(
                key: const ValueKey('hands-free-away-row'),
                leading: const Icon(Icons.timer_outlined),
                title: words,
                subtitle: beside
                    ? more
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [more, list]),
                trailing: beside ? list : null,
              );
            },
          ),
        ],
      ),
    );
  }
}
