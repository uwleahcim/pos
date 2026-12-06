part of '../print_layouts_screen.dart';

/// Which paper and which of its profiles is being edited, and what is done to a profile as a whole: a new
/// one, a copy, a new name, back to the standard fields, deleted, matched earlier or later.
mixin _PrintLayoutsProfiles on _PrintLayoutsCore, _PrintLayoutsPreview, _PrintLayoutsChanges {
  void _selectDocType(String docType) {
    if (_selectedDocType == docType && _activeProfile?.docType == docType) return;
    setState(() {
      _selectedDocType = docType;
      _selectedProfileId = _defaultProfileOf(docType)?.id;
      _rulesExpanded = false;
      _scenario = null;
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _scheduleHubPreview();
  }

  void _selectProfile(LayoutProfile target) {
    if (_selectedProfileId == target.id) return;
    setState(() {
      _selectedDocType = target.docType;
      _selectedProfileId = target.id;
      _rulesExpanded = false;
      _scenario = null;
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _scheduleHubPreview();
  }

  Future<void> _addProfile() async {
    final loaded = _loaded;
    if (loaded == null) return;
    final created = await showDialog<LayoutProfile>(
      context: context,
      builder: (_) =>
          NewLayoutProfileDialog(existing: _profiles, defaults: loaded.defaults, initialDocType: _selectedDocType),
    );
    if (created == null || !mounted) return;
    setState(() {
      // Insert right before the default profile of that docType so specific profiles match first.
      final defIdx = _profiles.indexWhere((p) => p.docType == created.docType && p.isDefault);
      if (defIdx >= 0) {
        _profiles = [..._profiles]..insert(defIdx, created);
      } else {
        _profiles = [..._profiles, created];
      }
      _selectedDocType = created.docType;
      _selectedProfileId = created.id;
      _rulesExpanded = true;
      _scenario = null;
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _scheduleHubPreview();
  }

  void _duplicateProfile(LayoutProfile source) {
    final taken = {for (final p in _profiles) p.id};
    var n = 2;
    var id = '${source.id}-copy';
    while (taken.contains(id)) {
      id = '${source.id}-copy-$n';
      n++;
    }
    final copy = source.copyWith(
      id: id,
      name: '${source.name} (copy)',
      isDefault: false,
      enabled: true,
      elements: [for (final el in source.elements) el.copyWith()],
    );
    setState(() {
      final idx = _profiles.indexWhere((p) => p.id == source.id);
      _profiles = [..._profiles]..insert(idx >= 0 ? idx : 0, copy);
      _selectedDocType = copy.docType;
      _selectedProfileId = copy.id;
      _rulesExpanded = true;
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _scheduleHubPreview();
  }

  Future<void> _renameProfile(LayoutProfile profile) async {
    final nextName = await showDialog<String>(
      context: context,
      builder: (_) => RenameLayoutProfileDialog(initialName: profile.name),
    );
    if (nextName == null || nextName.isEmpty || !mounted) return;
    _updateActiveProfile(profile.copyWith(name: nextName));
  }

  void _resetProfile(LayoutProfile profile) {
    final std =
        _loaded?.defaults.where((d) => d.id == profile.id).firstOrNull ??
        _loaded?.defaults.where((d) => d.docType == profile.docType && d.isDefault).firstOrNull;
    if (std == null) return;
    setState(() {
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _updateActiveProfile(
      profile.copyWith(paperWidth: '80mm', elements: [for (final el in std.elements) el.copyWith()]),
    );
  }

  void _deleteProfile(LayoutProfile profile) {
    if (profile.isDefault) return;
    setState(() {
      _profiles = [
        for (final p in _profiles)
          if (p.id != profile.id) p,
      ];
      final fallback = _defaultProfileOf(_selectedDocType) ?? _profiles.firstOrNull;
      _selectedProfileId = fallback?.id;
      if (fallback != null) _selectedDocType = fallback.docType;
      _rulesExpanded = false;
      _scenario = null;
      _expandedElementId = null;
      _lastFocusedElementId = null;
      _justInsertedElementId = null;
    });
    _scheduleHubPreview();
  }

  void _moveProfilePriority(LayoutProfile profile, int delta) {
    if (profile.isDefault) return;
    final sameNonDefault = [
      for (final p in _profiles)
        if (p.docType == profile.docType && !p.isDefault) p,
    ];
    final pos = sameNonDefault.indexWhere((p) => p.id == profile.id);
    final target = pos + delta;
    if (pos < 0 || target < 0 || target >= sameNonDefault.length) return;
    final other = sameNonDefault[target];
    final a = _profiles.indexOf(profile);
    final b = _profiles.indexOf(other);
    if (a < 0 || b < 0) return;
    setState(() {
      final list = [..._profiles];
      list[a] = other;
      list[b] = profile;
      _profiles = list;
    });
  }
}
