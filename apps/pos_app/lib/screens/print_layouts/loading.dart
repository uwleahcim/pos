part of '../print_layouts_screen.dart';

/// Reading the layouts from the hub, taking in what it answered (after a read and after a save), and
/// whether anything was changed since.
mixin _PrintLayoutsLoading on _PrintLayoutsCore, _PrintLayoutsPreview {
  String _savedSnapshot = '';

  String get _snapshot => jsonEncode({
    'profiles': [for (final p in _profiles) p.toJson()],
    'logos': [for (final l in _logos) l.toJson()],
  });

  bool get _changed => _loaded != null && _snapshot != _savedSnapshot;

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final settings = await widget.api.printLayouts();
      if (!mounted) return;
      if (settings == null) {
        setState(
          () => _loadError = const Unread(
            'This hub is older than customizable ticket and bill layouts. Update it first.',
            older: true,
          ),
        );
        return;
      }
      _applyLoaded(settings);
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = unread(err, 'The layouts'));
    }
  }

  void _applyLoaded(PrintLayoutsSettings settings, {String? keepProfileId}) {
    setState(() {
      _loaded = settings;
      _restaurant = settings.restaurant;
      _profiles = List.of(settings.profiles);
      _logos = List.of(settings.logos);
      _savedSnapshot = _snapshot;
      _problems = const [];
      if (keepProfileId != null && _profiles.any((p) => p.id == keepProfileId)) {
        _selectedProfileId = keepProfileId;
        _selectedDocType = _profiles.firstWhere((p) => p.id == keepProfileId).docType;
      } else if (_selectedProfileId == null || !_profiles.any((p) => p.id == _selectedProfileId)) {
        final chosen = _defaultProfileOf(_selectedDocType) ?? _profiles.firstOrNull;
        _selectedProfileId = chosen?.id;
        if (chosen != null) _selectedDocType = chosen.docType;
      } else {
        _selectedDocType = _profiles.firstWhere((p) => p.id == _selectedProfileId).docType;
      }
    });
    _scheduleHubPreview();
  }
}
