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
    final changes = catalog.changes();
    if (changes.isEmpty && !dryRun) return;
    setState(() => _busy = true);
    try {
      final result = await widget.api.saveMenu(_token!, changes, revision: catalog.revision, dryRun: dryRun);
      if (!mounted) return;
      final warnings = problemsFrom(result['warnings']);
      if (dryRun) {
        setState(() => _busy = false); // no spinner behind a dialog
        await _showProblems('Menu check', const [], warnings, ok: 'Nothing stops a save.');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${changes.length} ${changes.length == 1 ? 'change' : 'changes'}. '
            'Every terminal has the new menu within seconds.',
          ),
        ),
      );
      await _load();
      // (after the menu was read again: the mark comes with the button's "Saved")
      if (mounted) setState(() => _justSaved = true);
    } on ApiException catch (err) {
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
      final message = err.detail?['message'] as String?;
      await _showProblems(
        dryRun ? 'Menu check' : 'Not saved',
        errors.isEmpty ? [Problem(err.message, message ?? err.message)] : errors,
        problemsFrom(err.detail?['warnings']),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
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
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            content: SizedBox(
              width: adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 480, expandedWidth: 540),
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (errors.isEmpty && ok != null)
                    ListTile(
                      leading: Icon(Icons.check_circle, color: scheme.primary),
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

  Future<bool> _confirmLeave() async {
    if (!(_catalog?.dirty ?? false)) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your changes to the menu are not saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Discard changes')),
        ],
      ),
    );
    return leave ?? false;
  }
}
