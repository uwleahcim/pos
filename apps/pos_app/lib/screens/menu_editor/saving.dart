part of '../menu_editor.dart';

/// Check and Save: the changes sent to the hub in one go (or only held against its rules), what the hub
/// says is wrong with them, a menu somebody else saved meanwhile, and leaving with changes not saved.
mixin _MenuEditorSaving on _MenuEditorCore, _MenuEditorLoading {
  /// The menu was saved from this screen and nothing was changed since: the Save button shows the mark of
  /// what was just done until the next change.
  bool _justSaved = false;

  @override
  void _changed() {
    _justSaved = false;
    super._changed();
  }

  Future<void> _save({bool dryRun = false}) async {
    final catalog = _catalog;
    if (!mounted || catalog == null || _busy) return; // (not mounted: signed in again for a screen that is gone)
    final changes = catalog.changes(), count = catalog.countOf(changes);
    if (changes.isEmpty && !dryRun) return;
    setState(() => _busy = true);
    try {
      final warnings = await widget.api.saveMenu(_token!, changes, revision: catalog.revision, dryRun: dryRun);
      if (!mounted) return;
      if (dryRun) {
        setState(() => _busy = false); // no spinner behind a dialog
        await _showProblems('Menu check', const [], warnings, ok: 'Nothing stops a save.');
        return;
      }
      await _saved(count);
    } on ApiException catch (err) {
      // The menu was saved since it was read here: by this very save, where the hub took it and its answer was
      // lost on the way. Then nothing is left to save, or to check, and nobody else saved anything.
      if (err.status == 409 && changes.isNotEmpty && await _hubHas(changes)) {
        if (mounted) await _saved(count);
        return;
      }
      if (!mounted) return;
      setState(() => _busy = false); // no spinner behind a dialog
      if (err.status == 401 && await _signIn()) {
        return _save(dryRun: dryRun); // the hour is up: sign in again and send the same changes
      }
      if (!mounted) return;
      if (err.status == 409) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Someone else saved the menu'),
            scrollable: true,
            content: const Text(
              'The menu changed since you opened it. Reload to see their changes, then make yours again.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Keep editing')),
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  _load();
                },
                child: const Text('Reload'),
              ),
            ],
          ),
        );
        return;
      }
      final errors = problemsFrom(err.detail?['errors']);
      await _showProblems(
        dryRun
            ? 'Menu check'
            : err.unsure
            ? 'Not sure it was saved'
            : 'Not saved',
        errors.isEmpty
            ? [Problem(err.word ?? '', notDone(err, dryRun ? 'nothing was checked' : 'nothing was saved'))]
            : errors,
        problemsFrom(err.detail?['warnings']),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What a save that went through brings: it is said, the menu is read again, and the button has its mark.
  Future<void> _saved(int changes) async {
    ScaffoldMessenger.of(context).say(
      SnackBar(
        content: Text(
          'Saved $changes ${changes == 1 ? 'change' : 'changes'}. '
          'Every terminal has the new menu within seconds.',
        ),
      ),
    );
    await _load();
    // (after the menu was read again: the mark comes with the button's "Saved")
    if (mounted) setState(() => _justSaved = true);
  }

  /// Whether the menu the hub has now holds all of [changes]; not where it cannot be read.
  Future<bool> _hubHas(List<Map<String, dynamic>> changes) async {
    try {
      return (await widget.api.adminMenu(_token!)).has(changes);
    } on ApiException {
      return false;
    }
  }

  Future<void> _showProblems(String title, List<Problem> errors, List<Problem> warnings, {String? ok}) =>
      showDialog<void>(
        context: context,
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          final warn = PosColors.of(context).timerWarn;
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: boxWidth,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (errors.isEmpty && ok != null)
                    ListTile(
                      leading: Icon(Icons.check_circle, color: goodInk(context)),
                      title: Text(ok),
                    ),
                  for (final p in errors)
                    ListTile(
                      leading: Icon(Icons.error, color: scheme.error),
                      title: Text(p.message),
                    ),
                  for (final p in warnings)
                    ListTile(
                      leading: Icon(Icons.warning_amber, color: warn),
                      title: Text(p.message),
                    ),
                ],
              ),
            ),
            actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
          );
        },
      );

  /// Reload in the bar: the menu as the hub has it now, in place of this one.
  Future<void> _reload() async {
    if (await _confirmLoss('Reload without saving?')) await _load();
  }

  /// Whether what was typed here and not saved may go: asked, where there is any.
  Future<bool> _confirmLoss(String question) async {
    if (!(_catalog?.dirty ?? false)) return true;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        scrollable: true,
        content: const Text('Your changes to the menu are not saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Discard changes')),
        ],
      ),
    );
    return sure ?? false;
  }
}
