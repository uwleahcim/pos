part of '../print_layouts_screen.dart';

/// What the print layout editor draws: the bar with Print a sample and the profile's menu, then the
/// editor and the paper side by side, or on a narrow screen one over the other.
mixin _PrintLayoutsView
    on
        _PrintLayoutsCore,
        _PrintLayoutsPreview,
        _PrintLayoutsLoading,
        _PrintLayoutsSaving,
        _PrintLayoutsProfiles,
        _PrintLayoutsCanvas {
  bool _mobilePreview = false;

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    final profile = _activeProfile;
    final wide = MediaQuery.sizeOf(context).width >= 840;

    return SaveBarScaffold(
      saveKey: const ValueKey('layouts-save'),
      changed: _changed,
      onSave: _saving ? null : _save,
      problems: _problems,
      waiting: 'Layout changes not saved',
      unsaved: 'Your ticket and bill layout changes are not saved.',
      maxWidth: wide ? 1120 : 640,
      appBar: AppBar(
        title: const Text('Ticket and bill layouts'),
        actions: [
          if (loaded != null && profile != null) ...[
            if (wide)
              TextButton.icon(
                key: const ValueKey('layout-sample'),
                onPressed: _sampling || loaded.printers.isEmpty ? null : _printSample,
                icon: const Icon(Icons.print_outlined),
                label: const Text('Print a sample'),
              )
            else
              IconButton(
                key: const ValueKey('layout-sample'),
                tooltip: 'Print a sample',
                onPressed: _sampling || loaded.printers.isEmpty ? null : _printSample,
                icon: const Icon(Icons.print_outlined),
              ),
            PopupMenuButton<String>(
              key: const ValueKey('layout-profile-menu'),
              tooltip: 'Profile actions',
              onSelected: (action) {
                switch (action) {
                  case 'duplicate':
                    _duplicateProfile(profile);
                  case 'rename':
                    _renameProfile(profile);
                  case 'earlier':
                    _moveProfilePriority(profile, -1);
                  case 'later':
                    _moveProfilePriority(profile, 1);
                  case 'reset':
                    _resetProfile(profile);
                  case 'delete':
                    _deleteProfile(profile);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'duplicate', child: Text('Duplicate profile')),
                const PopupMenuItem(value: 'rename', child: Text('Rename profile…')),
                if (!profile.isDefault) ...[
                  const PopupMenuItem(value: 'earlier', child: Text('Higher matching priority')),
                  const PopupMenuItem(value: 'later', child: Text('Lower matching priority')),
                ],
                const PopupMenuItem(value: 'reset', child: Text('Reset fields to standard')),
                if (!profile.isDefault) const PopupMenuItem(value: 'delete', child: Text('Delete profile')),
              ],
            ),
          ],
        ],
      ),
      child: _loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Try again')),
                  ],
                ),
              ),
            )
          : loaded == null || profile == null
          ? const Center(child: ExpressiveLoadingIndicator())
          : wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _editorList(context, loaded, profile)),
                const VerticalDivider(width: 1),
                SizedBox(width: 390, child: _previewPane(context, profile)),
              ],
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  // the app's buttons for one of two, as the order screen has them for its menus: no tick
                  child: ExpressiveButtonGroup<bool>(
                    key: const ValueKey('layout-mobile-view'),
                    expand: true,
                    height: 40,
                    compactPadding: true,
                    segments: const [
                      ExpressiveSegment(value: false, label: 'Edit', icon: Icons.tune_outlined),
                      ExpressiveSegment(value: true, label: 'Preview', icon: Icons.receipt_long_outlined),
                    ],
                    selected: _mobilePreview,
                    onSelected: (preview) => setState(() => _mobilePreview = preview),
                  ),
                ),
                Expanded(
                  // The paper comes up over the editor, which is kept under it: back from the paper, the
                  // editor is scrolled where it was, with the row that was open still open.
                  child: ComesOver(
                    over: _mobilePreview,
                    under: _editorList(context, loaded, profile),
                    child: _mobilePreview ? _previewPane(context, profile) : null,
                  ),
                ),
              ],
            ),
    );
  }
}
