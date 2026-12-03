import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../print_layouts.dart';
import '../print_log.dart';
import 'paper_view.dart';
import 'print_layouts_dialogs.dart';
import 'save_bar.dart';

/// Editor for customizing how printers print kitchen tickets, bar tickets, guest bills, paid receipts,
/// pack sheets and bag labels: enable or disable fields, rearrange their order, change text and roll sizes,
/// add 2D barcodes (QR, PDF417, Data Matrix), monochrome logos, custom text, tip guides, dividers and
/// spacers, and manage profiles per document and order type.
class PrintLayoutsScreen extends StatefulWidget {
  const PrintLayoutsScreen({super.key, required this.api, required this.token, this.initialDocType});

  final PosApi api;
  final String token;
  final String? initialDocType;

  @override
  State<PrintLayoutsScreen> createState() => _PrintLayoutsScreenState();
}

class _PrintLayoutsScreenState extends State<PrintLayoutsScreen> {
  PrintLayoutsSettings? _loaded;
  String? _loadError;
  List<LayoutProfile> _profiles = [];
  List<LayoutLogo> _logos = [];
  String _savedSnapshot = '';

  String _familyFilter = 'all'; // all | ticket | bill | other
  String? _selectedProfileId;
  String? _expandedElementId;
  String? _scenario;
  ExistingTicketSummary? _selectedTicket;
  String? _selectedTicketStation;
  bool _mobilePreview = false;

  bool _saving = false;
  bool _sampling = false;
  List<SaveProblem> _problems = const [];

  Timer? _previewDebounce;
  List<List<PaperStep>>? _hubPreviewPages;
  String _hubPreviewKey = '';
  final Map<String, PaperStep> _barcodeCache = {};

  String get _snapshot => jsonEncode({
    'profiles': [for (final p in _profiles) p.toJson()],
    'logos': [for (final l in _logos) l.toJson()],
  });

  bool get _changed => _loaded != null && _snapshot != _savedSnapshot;

  LayoutProfile? get _activeProfile {
    if (_profiles.isEmpty) return null;
    return _profiles.where((p) => p.id == _selectedProfileId).firstOrNull ?? _profiles.first;
  }

  List<LayoutProfile> get _visibleProfiles => [
    for (final p in _profiles)
      if (_familyFilter == 'all' ||
          (_familyFilter == 'other' ? (p.docType == 'pack' || p.docType == 'labels') : p.docType == _familyFilter))
        p,
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialDocType case final dt?) {
      _familyFilter = (dt == 'pack' || dt == 'labels') ? 'other' : dt;
    }
    _load();
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final settings = await widget.api.printLayouts();
      if (!mounted) return;
      if (settings == null) {
        setState(() => _loadError = 'This hub is older than customizable ticket and bill layouts. Update it first.');
        return;
      }
      _applyLoaded(settings);
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = err.message);
    }
  }

  void _applyLoaded(PrintLayoutsSettings settings, {String? keepProfileId}) {
    setState(() {
      _loaded = settings;
      _profiles = List.of(settings.profiles);
      _logos = List.of(settings.logos);
      _savedSnapshot = _snapshot;
      _problems = const [];
      final wantedType = widget.initialDocType;
      if (keepProfileId != null && _profiles.any((p) => p.id == keepProfileId)) {
        _selectedProfileId = keepProfileId;
      } else if (_selectedProfileId == null || !_profiles.any((p) => p.id == _selectedProfileId)) {
        final matchType = wantedType == null
            ? null
            : _profiles.where((p) => p.docType == wantedType && p.isDefault).firstOrNull ??
                  _profiles.where((p) => p.docType == wantedType).firstOrNull;
        _selectedProfileId = (matchType ?? _profiles.firstOrNull)?.id;
      }
    });
    _scheduleHubPreview();
  }

  void _updateActiveProfile(LayoutProfile next) {
    final idx = _profiles.indexWhere((p) => p.id == next.id);
    if (idx < 0) return;
    setState(() {
      _profiles = [..._profiles]..[idx] = next;
      _problems = const [];
      if (_selectedTicket == null) _hubPreviewPages = null;
    });
    _scheduleHubPreview();
  }

  void _updateElement(String elementId, LayoutElement Function(LayoutElement current) edit) {
    final profile = _activeProfile;
    if (profile == null) return;
    final idx = profile.elements.indexWhere((e) => e.id == elementId);
    if (idx < 0) return;
    final updated = [...profile.elements]..[idx] = edit(profile.elements[idx]);
    _updateActiveProfile(profile.copyWith(elements: updated));
  }

  void _moveElement(int from, int to) {
    final profile = _activeProfile;
    if (profile == null) return;
    if (from < 0 || from >= profile.elements.length || to < 0 || to >= profile.elements.length || from == to) return;
    final list = [...profile.elements];
    final moved = list.removeAt(from);
    list.insert(to, moved);
    _updateActiveProfile(profile.copyWith(elements: list));
  }

  void _removeElement(String elementId) {
    final profile = _activeProfile;
    if (profile == null) return;
    final next = [
      for (final el in profile.elements)
        if (el.id != elementId || el.isField) el,
    ];
    if (_expandedElementId == elementId) _expandedElementId = null;
    _updateActiveProfile(profile.copyWith(elements: next));
  }

  String _previewRequestKey(LayoutProfile profile) => jsonEncode({
    'p': profile.toJson(),
    'l': [for (final l in _logos) l.toJson()],
    's': _scenario,
    'o': _selectedTicket?.orderId,
    'st': _selectedTicketStation,
  });

  void _scheduleHubPreview({bool immediate = false}) {
    _previewDebounce?.cancel();
    final profile = _activeProfile;
    if (profile == null) return;
    final reqKey = _previewRequestKey(profile);
    final chosenOrderId = _selectedTicket?.orderId;
    final chosenStation = profile.docType == 'ticket' ? _selectedTicketStation : null;
    final delay = immediate ? Duration.zero : Duration(milliseconds: chosenOrderId != null ? 50 : 180);
    _previewDebounce = Timer(delay, () async {
      if (!mounted) return;
      try {
        final pages = await widget.api.previewPrintLayout(
          widget.token,
          profile: profile,
          logos: _logos,
          scenario: chosenOrderId == null ? _scenario : null,
          orderId: chosenOrderId,
          station: chosenStation,
        );
        if (!mounted) return;
        setState(() {
          _hubPreviewKey = reqKey;
          _hubPreviewPages = pages;
          for (final page in pages) {
            for (final step in page) {
              if (step.kind == 'barcode' && step.bits.isNotEmpty) {
                _barcodeCache['${step.sym}:${step.graphicSize}:${step.effectiveAlign}:${step.text}'] = step;
              }
            }
          }
        });
      } on ApiException {
        // Offline or validation draft: local 0-ms preview continues seamlessly.
      }
    });
  }

  List<List<PaperStep>> _currentPreviewPages(LayoutProfile profile) {
    final reqKey = _previewRequestKey(profile);
    if (_hubPreviewPages != null && (_hubPreviewKey == reqKey || _selectedTicket != null)) {
      return _hubPreviewPages!;
    }
    return buildInstantPreview(profile, _logos, scenario: _scenario, cachedBarcodes: _barcodeCache);
  }

  Future<void> _pickExistingTicket() async {
    final loaded = _loaded;
    if (loaded == null) return;
    final picked = await showDialog<ExistingTicketSummary>(
      context: context,
      builder: (_) => PickExistingTicketDialog(
        api: widget.api,
        initialTickets: loaded.existingTickets,
        selectedOrderId: _selectedTicket?.orderId,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedTicket = picked;
      _selectedTicketStation = null;
      _scenario = null;
      _hubPreviewPages = null;
    });
    _scheduleHubPreview(immediate: true);
  }

  void _clearExistingTicket() {
    setState(() {
      _selectedTicket = null;
      _selectedTicketStation = null;
      _hubPreviewPages = null;
    });
    _scheduleHubPreview();
  }

  Future<void> _save() async {
    if (_saving) return;
    final keepId = _activeProfile?.id;
    setState(() {
      _saving = true;
      _problems = const [];
    });
    try {
      final saved = await widget.api.savePrintLayouts(widget.token, profiles: _profiles, logos: _logos);
      if (!mounted) return;
      _applyLoaded(saved, keepProfileId: keepId);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Layouts saved: the next ticket or bill prints by them')));
    } on ApiException catch (err) {
      if (!mounted) return;
      final text = err.detail?['message'] as String? ?? err.message;
      setState(() => _problems = [(about: null, text: text)]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printSample() async {
    final profile = _activeProfile;
    final loaded = _loaded;
    if (profile == null || loaded == null || _sampling) return;
    String? chosenPrinter;
    if (loaded.printers.length > 1) {
      chosenPrinter = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('Print sample "${profile.name}" at…', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              const Divider(height: 1),
              for (final p in loaded.printers)
                ListTile(
                  key: ValueKey('sample-printer:${p.id}'),
                  leading: const Icon(Icons.print_outlined),
                  title: Text(p.name),
                  onTap: () => Navigator.of(context).pop(p.id),
                ),
            ],
          ),
        ),
      );
      if (chosenPrinter == null || !mounted) return;
    }

    setState(() => _sampling = true);
    try {
      final chosenOrderId = _selectedTicket?.orderId;
      final at = await widget.api.printLayoutSample(
        widget.token,
        profile: profile,
        logos: _logos,
        scenario: chosenOrderId == null ? _scenario : null,
        orderId: chosenOrderId,
        station: profile.docType == 'ticket' ? _selectedTicketStation : null,
        printer: chosenPrinter,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sample "${profile.name}" is printing at ${at.isEmpty ? 'the printer' : at}')),
      );
    } on ApiException catch (err) {
      if (!mounted) return;
      final msg = err.detail?['message'] as String? ?? err.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _sampling = false);
    }
  }

  Future<void> _addProfile() async {
    final loaded = _loaded;
    if (loaded == null) return;
    final created = await showDialog<LayoutProfile>(
      context: context,
      builder: (_) => NewLayoutProfileDialog(existing: _profiles, defaults: loaded.defaults),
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
      _selectedProfileId = created.id;
      _scenario = null;
      if (_familyFilter != 'all') {
        _familyFilter = (created.docType == 'pack' || created.docType == 'labels') ? 'other' : created.docType;
      }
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
      _selectedProfileId = copy.id;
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
      _selectedProfileId = _visibleProfiles.firstOrNull?.id ?? _profiles.firstOrNull?.id;
      _scenario = null;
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

  Future<void> _addElement() async {
    final profile = _activeProfile;
    if (profile == null) return;
    final kind = await showDialog<String>(
      context: context,
      builder: (_) => AddLayoutElementDialog(docType: profile.docType),
    );
    if (kind == null || !mounted) return;

    final actualKind = kind == 'barcode_delivery' ? 'barcode_2d' : kind;
    final uid = '$actualKind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    LayoutElement added;
    if (kind == 'logo') {
      var logo = _logos.firstOrNull;
      if (logo == null) {
        logo = await _openLogoCreator();
        if (logo == null || !mounted) return;
      }
      added = LayoutElement(id: uid, kind: 'logo', logoId: logo.id, size: 'medium', align: 'center');
    } else if (kind == 'barcode_delivery' ||
        (kind == 'barcode_2d' && (profile.match.orderTypes.contains('delivery') || _scenario == 'delivery'))) {
      added = LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: '{maps_url}',
        caption: 'Directions: {address}',
        size: 'medium',
        align: 'center',
      );
      if (profile.docType == 'ticket' || profile.docType == 'bill') {
        _scenario = 'delivery';
      }
    } else if (kind == 'barcode_2d') {
      final defaultData = profile.docType == 'bill' ? 'https://pay.pos.local/{order_id}?due={due}' : 'ORD:{order_id}';
      final defaultCap = profile.docType == 'bill' ? 'Scan for order {short_id}' : 'Order #{order_no}';
      added = LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: defaultData,
        caption: defaultCap,
        size: 'medium',
        align: 'center',
      );
    } else if (kind == 'custom_text') {
      added = LayoutElement(
        id: uid,
        kind: 'custom_text',
        text: profile.docType == 'bill' ? 'Follow us @goldendragon' : '*** CHECK ALLERGIES ***',
        size: 'normal',
        bold: profile.docType != 'bill',
        align: 'center',
      );
    } else if (kind == 'tip_guide') {
      added = LayoutElement(
        id: uid,
        kind: 'tip_guide',
        percents: const [18, 20, 25],
        tipBase: 'before_tax',
        tipLine: true,
        signatureLine: false,
        size: 'normal',
        align: 'center',
      );
    } else if (kind == 'divider') {
      added = LayoutElement(id: uid, kind: 'divider', style: 'dashed');
    } else {
      added = LayoutElement(id: uid, kind: 'spacer', lines: 1);
    }

    final nextElements = kind == 'logo' ? [added, ...profile.elements] : [...profile.elements, added];
    setState(() => _expandedElementId = added.id);
    _updateActiveProfile(profile.copyWith(elements: nextElements));
  }

  Future<LayoutLogo?> _openLogoCreator() async {
    final created = await showDialog<LayoutLogo>(
      context: context,
      builder: (_) => LogoCreatorDialog(api: widget.api, token: widget.token),
    );
    if (created == null || !mounted) return null;
    setState(() => _logos = [..._logos, created]);
    return created;
  }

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
          ? const Center(child: CircularProgressIndicator())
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
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, icon: Icon(Icons.tune_outlined), label: Text('Edit')),
                      ButtonSegment(value: true, icon: Icon(Icons.receipt_long_outlined), label: Text('Preview')),
                    ],
                    selected: {_mobilePreview},
                    onSelectionChanged: (s) => setState(() => _mobilePreview = s.first),
                  ),
                ),
                Expanded(
                  child: _mobilePreview ? _previewPane(context, profile) : _editorList(context, loaded, profile),
                ),
              ],
            ),
    );
  }

  Widget _editorList(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final visible = _visibleProfiles;

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, index, animation) => AnimatedBuilder(
        animation: animation,
        builder: (context, child) => Material(
          type: MaterialType.transparency,
          elevation: 6 * Curves.easeInOut.transform(animation.value),
          borderRadius: BorderRadius.circular(12),
          child: child,
        ),
        child: child,
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Document family filter & profile chips
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (code, label) in const [
                ('all', 'All'),
                ('ticket', 'Tickets'),
                ('bill', 'Bills & receipts'),
                ('other', 'Pack & labels'),
              ])
                ChoiceChip(
                  key: ValueKey('family:$code'),
                  label: Text(label),
                  selected: _familyFilter == code,
                  onSelected: (_) => setState(() {
                    _familyFilter = code;
                    final nextVisible = _visibleProfiles;
                    if (!nextVisible.any((p) => p.id == _selectedProfileId) && nextVisible.isNotEmpty) {
                      _selectedProfileId = nextVisible.first.id;
                      _scenario = null;
                      _expandedElementId = null;
                      _scheduleHubPreview();
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final p in visible)
                ChoiceChip(
                  key: ValueKey('profile:${p.id}'),
                  avatar: Icon(switch (p.docType) {
                    'bill' => Icons.receipt_long_outlined,
                    'pack' => Icons.checklist_outlined,
                    'labels' => Icons.label_outline,
                    _ => Icons.restaurant_menu_outlined,
                  }, size: 16),
                  label: Text(p.name),
                  selected: p.id == profile.id,
                  onSelected: (_) {
                    setState(() {
                      _selectedProfileId = p.id;
                      _scenario = null;
                      _expandedElementId = null;
                    });
                    _scheduleHubPreview();
                  },
                ),
              ActionChip(
                key: const ValueKey('layout-profile-add'),
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('New profile'),
                onPressed: _addProfile,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Active profile configuration card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(profile.name, style: theme.textTheme.titleMedium),
                            const SizedBox(height: 2),
                            Text(
                              profile.match.describe(
                                docType: profile.docType,
                                isDefault: profile.isDefault,
                                stationNames: loaded.stationNames,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (!profile.isDefault)
                        Switch(
                          key: const ValueKey('profile-enabled'),
                          value: profile.enabled,
                          onChanged: (on) => _updateActiveProfile(profile.copyWith(enabled: on)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Paper width', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(
                    key: const ValueKey('layout-paper-width'),
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        key: const ValueKey('paper-width:80mm'),
                        label: const Text('80 mm (standard)'),
                        selected: profile.paperWidth == '80mm',
                        onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '80mm')),
                      ),
                      ChoiceChip(
                        key: const ValueKey('paper-width:58mm'),
                        label: const Text('58 mm (narrow)'),
                        selected: profile.paperWidth == '58mm',
                        onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '58mm')),
                      ),
                    ],
                  ),
                  if (!profile.isDefault && (profile.docType == 'ticket' || profile.docType == 'bill')) ...[
                    const SizedBox(height: 12),
                    _matchRulesEditor(context, loaded, profile),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. Fields and custom elements header + Add element button
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Fields & elements', style: theme.textTheme.titleMedium),
                  Text(
                    'Drag by the handle to reorder, turn fields on or off, or tap one to change its size and style.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('layout-element-add'),
                onPressed: _addElement,
                icon: const Icon(Icons.add),
                label: const Text('Add element'),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
      itemCount: profile.elements.length,
      onReorderItem: _moveElement,
      itemBuilder: (context, idx) =>
          _elementCard(context, loaded, profile, profile.elements[idx], idx, profile.elements.length),
    );
  }

  Widget _matchRulesEditor(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final match = profile.match;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (profile.docType == 'bill') ...[
          Text('Check status', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (val, label) in const [
                ('any', 'Any check'),
                ('unpaid', 'Unpaid bill'),
                ('paid', 'Paid receipt'),
              ])
                ChoiceChip(
                  key: ValueKey('match-pay:$val'),
                  label: Text(label),
                  selected: match.paymentState == val,
                  onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(paymentState: val))),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Text('Order types (none ticked = any)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in orderTypeLabels.entries)
              FilterChip(
                key: ValueKey('match-order:$key'),
                label: Text(value),
                selected: match.orderTypes.contains(key),
                onSelected: (on) {
                  final next = [
                    for (final k in orderTypeLabels.keys)
                      if (k == key ? on : match.orderTypes.contains(k)) k,
                  ];
                  _updateActiveProfile(profile.copyWith(match: match.copyWith(orderTypes: next)));
                },
              ),
          ],
        ),
        if (profile.docType == 'ticket') ...[
          const SizedBox(height: 10),
          Text('Copy kind', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Any ticket'),
                selected: match.bagCopy == null,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: null))),
              ),
              ChoiceChip(
                label: const Text('Bag copy only'),
                selected: match.bagCopy == true,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: true))),
              ),
              ChoiceChip(
                label: const Text('Cooking stations only'),
                selected: match.bagCopy == false,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: false))),
              ),
            ],
          ),
          if (loaded.stations.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Stations (none ticked = all stations)', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final st in loaded.stations)
                  FilterChip(
                    key: ValueKey('match-station:${st.code}'),
                    label: Text(st.name),
                    selected: match.stations.contains(st.code),
                    onSelected: (on) {
                      final next = [
                        for (final s in loaded.stations)
                          if (s.code == st.code ? on : match.stations.contains(s.code)) s.code,
                      ];
                      _updateActiveProfile(profile.copyWith(match: match.copyWith(stations: next)));
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text('Ticket kinds (none ticked = all)', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(:key, :value) in ticketKindLabels.entries)
                FilterChip(
                  key: ValueKey('match-kind:$key'),
                  label: Text(value),
                  selected: match.ticketKinds.contains(key),
                  onSelected: (on) {
                    final next = [
                      for (final k in ticketKindLabels.keys)
                        if (k == key ? on : match.ticketKinds.contains(k)) k,
                    ];
                    _updateActiveProfile(profile.copyWith(match: match.copyWith(ticketKinds: next)));
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  static const _twoColumnFields = {'ticket_meta', 'order_info', 'server_date', 'items', 'subtotal_tax', 'total'};

  String _effectiveScenario(LayoutProfile profile) {
    if (_scenario != null) return _scenario!;
    final otypes = profile.match.orderTypes;
    return switch (profile.docType) {
      'ticket' =>
        otypes.contains('delivery')
            ? 'delivery'
            : otypes.contains('tab')
            ? 'bar'
            : (otypes.contains('takeout') || profile.match.bagCopy == true)
            ? 'takeout'
            : 'dine_in',
      'bill' =>
        otypes.contains('delivery')
            ? 'delivery'
            : profile.match.paymentState == 'paid'
            ? 'paid'
            : 'unpaid',
      _ => 'default',
    };
  }

  void _ensureElementScenario(LayoutProfile profile, LayoutElement el) {
    if (_selectedTicket != null || !el.isField) return;
    final cur = _effectiveScenario(profile);
    String? needed;
    if (profile.docType == 'bill' && el.field == 'delivery_info' && cur != 'delivery') {
      needed = 'delivery';
    } else if (profile.docType == 'ticket') {
      switch (el.field) {
        case 'order_banner':
          if (cur == 'dine_in') needed = 'takeout';
        case 'promised_time' || 'payment_status' || 'bag_items':
          if (cur != 'takeout' && cur != 'delivery') needed = 'takeout';
        case 'course':
          if (cur != 'dine_in') needed = 'dine_in';
      }
    }
    if (needed != null && needed != _scenario) {
      _scenario = needed;
      _hubPreviewPages = null;
      _scheduleHubPreview();
    }
  }

  String _elementTitle(PrintLayoutsSettings loaded, String docType, LayoutElement el) {
    if (el.isField) {
      return loaded.catalog.specOf(docType, el.field)?.label ?? el.field;
    }
    return switch (el.kind) {
      'barcode_2d' => () {
        final fmt = symbologyLabels[el.symbology] ?? '2D barcode';
        return el.usesDeliveryAddress ? '$fmt · Delivery address' : fmt;
      }(),
      'logo' => () {
        final found = _logos.where((l) => l.id == el.logoId).firstOrNull ?? _logos.firstOrNull;
        return found == null ? 'Logo' : 'Logo · ${found.name}';
      }(),
      'custom_text' => 'Custom text',
      'tip_guide' => 'Suggested tips & signature',
      'divider' => 'Divider line',
      _ => 'Blank space (${el.lines} ${el.lines == 1 ? 'line' : 'lines'})',
    };
  }

  String _elementSubtitle(PrintLayoutsSettings loaded, String docType, LayoutElement el) {
    if (!el.enabled) return 'Hidden';
    if (el.kind == 'divider') return ruleStyleLabels[el.style] ?? el.style;
    if (el.kind == 'spacer') return '${el.lines} blank ${el.lines == 1 ? 'line' : 'lines'}';
    if (el.kind == 'logo') return '${graphicSizeLabels[el.size] ?? el.size} · ${el.align}';
    if (el.kind == 'barcode_2d') {
      final sz = graphicSizeLabels[el.size] ?? el.size;
      return el.usesDeliveryAddress ? '$sz · Opens delivery address in Maps' : '$sz · ${el.data}';
    }
    if (el.kind == 'custom_text') {
      final first = el.text.split('\n').first.trim();
      return '${textSizeLabels[el.size] ?? el.size}${el.bold ? ' · Bold' : ''}${first.isEmpty ? '' : ' · "$first"'}';
    }
    if (el.kind == 'tip_guide') {
      final pcts = el.percents.isEmpty ? 'Blank tip lines' : el.percents.map((p) => '$p%').join(' / ');
      return '$pcts · ${el.tipBase == 'after_tax' ? 'after tax' : 'before tax'}';
    }
    if (el.field.endsWith('_rule')) {
      final st = el.options['style'] as String? ?? 'dashed';
      return ruleStyleLabels[st] ?? st;
    }
    final showAlign = !_twoColumnFields.contains(el.field);
    final parts = <String>[
      textSizeLabels[el.size] ?? el.size,
      if (el.bold) 'Bold',
      if (el.invert) 'Inverted',
      if (showAlign && el.align != 'left') el.align,
    ];
    return parts.join(' · ');
  }

  IconData _elementIcon(LayoutElement el) => switch (el.kind) {
    'barcode_2d' => el.usesDeliveryAddress ? Icons.pin_drop_outlined : Icons.qr_code_2_outlined,
    'logo' => Icons.image_outlined,
    'custom_text' => Icons.notes_outlined,
    'tip_guide' => Icons.percent_outlined,
    'divider' => Icons.horizontal_rule_outlined,
    'spacer' => Icons.expand_outlined,
    _ => el.field.endsWith('_rule') ? Icons.horizontal_rule_outlined : Icons.view_headline_outlined,
  };

  Widget _elementCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement el,
    int index,
    int total,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final open = _expandedElementId == el.id;

    return Card(
      key: ValueKey('element:${el.id}'),
      margin: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() {
              final opening = !open;
              _expandedElementId = opening ? el.id : null;
              if (opening) _ensureElementScenario(profile, el);
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    enabled: total > 1,
                    child: MouseRegion(
                      cursor: total > 1 ? SystemMouseCursors.grab : SystemMouseCursors.basic,
                      child: Tooltip(
                        message: 'Drag to reorder',
                        child: Padding(
                          key: ValueKey('drag:${el.id}'),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                          child: Icon(Icons.drag_indicator, size: 20, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 24,
                        height: 22,
                        child: IconButton(
                          key: ValueKey('up:${el.id}'),
                          padding: EdgeInsets.zero,
                          iconSize: 17,
                          tooltip: 'Move up',
                          onPressed: index > 0 ? () => _moveElement(index, index - 1) : null,
                          icon: const Icon(Icons.keyboard_arrow_up),
                        ),
                      ),
                      SizedBox(
                        width: 24,
                        height: 22,
                        child: IconButton(
                          key: ValueKey('down:${el.id}'),
                          padding: EdgeInsets.zero,
                          iconSize: 17,
                          tooltip: 'Move down',
                          onPressed: index < total - 1 ? () => _moveElement(index, index + 1) : null,
                          icon: const Icon(Icons.keyboard_arrow_down),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: ReorderableDelayedDragStartListener(
                      index: index,
                      enabled: total > 1,
                      child: Row(
                        children: [
                          Icon(_elementIcon(el), size: 20, color: el.enabled ? scheme.primary : scheme.outline),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _elementTitle(loaded, profile.docType, el),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: el.enabled ? null : scheme.outline,
                                  ),
                                ),
                                Text(
                                  _elementSubtitle(loaded, profile.docType, el),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!el.isField)
                    IconButton(
                      key: ValueKey('delete:${el.id}'),
                      tooltip: 'Remove element',
                      iconSize: 20,
                      onPressed: () => _removeElement(el.id),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
                  Switch(
                    key: ValueKey('toggle:${el.id}'),
                    value: el.enabled,
                    onChanged: (on) {
                      if (on) _ensureElementScenario(profile, el);
                      _updateElement(el.id, (cur) => cur.copyWith(enabled: on));
                    },
                  ),
                ],
              ),
            ),
          ),
          if (open) ...[
            const Divider(height: 1),
            Padding(padding: const EdgeInsets.all(12), child: _elementInspector(context, loaded, profile, el)),
          ],
        ],
      ),
    );
  }

  Widget _elementInspector(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile, LayoutElement el) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spec = el.isField ? loaded.catalog.specOf(profile.docType, el.field) : null;
    final isRuleField = el.isField && el.field.endsWith('_rule');

    if (el.kind == 'divider' || isRuleField) {
      final curStyle = isRuleField ? (el.options['style'] as String? ?? 'dashed') : el.style;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (spec != null && spec.about.isNotEmpty) ...[
            Text(spec.about, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(:key, :value) in ruleStyleLabels.entries)
                ChoiceChip(
                  key: ValueKey('rule-style:${el.id}:$key'),
                  label: Text(value),
                  selected: curStyle == key,
                  onSelected: (_) => _updateElement(
                    el.id,
                    (c) => isRuleField ? c.copyWith(options: {...c.options, 'style': key}) : c.copyWith(style: key),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    if (el.kind == 'spacer') {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var n = 1; n <= 6; n++)
            ChoiceChip(
              key: ValueKey('spacer-lines:${el.id}:$n'),
              label: Text('$n ${n == 1 ? 'line' : 'lines'}'),
              selected: el.lines == n,
              onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(lines: n)),
            ),
        ],
      );
    }

    final isGraphic = el.kind == 'logo' || el.kind == 'barcode_2d';
    final showAlign = !(el.isField && _twoColumnFields.contains(el.field));
    final sizeChoices = isGraphic
        ? {
            for (final MapEntry(:key, :value) in graphicSizeLabels.entries)
              if (el.kind != 'barcode_2d' || key != 'full') key: value,
          }
        : textSizeLabels;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (spec != null && spec.about.isNotEmpty) ...[
          Text(spec.about, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 10),
        ],
        Text('Size', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in sizeChoices.entries)
              ChoiceChip(
                key: ValueKey('size:${el.id}:$key'),
                label: Text(value),
                selected: el.size == key,
                onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(size: key)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(showAlign ? 'Alignment & style' : 'Style', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (showAlign)
              for (final (al, label) in const [('left', 'Left'), ('center', 'Center'), ('right', 'Right')])
                ChoiceChip(
                  key: ValueKey('align:${el.id}:$al'),
                  label: Text(label),
                  selected: el.align == al,
                  onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(align: al)),
                ),
            if (!isGraphic && el.kind != 'tip_guide') ...[
              FilterChip(
                key: ValueKey('bold:${el.id}'),
                label: const Text('Bold'),
                selected: el.bold,
                onSelected: (on) => _updateElement(el.id, (c) => c.copyWith(bold: on)),
              ),
              FilterChip(
                key: ValueKey('invert:${el.id}'),
                label: const Text('White on black'),
                selected: el.invert,
                onSelected: (on) => _updateElement(el.id, (c) => c.copyWith(invert: on)),
              ),
            ],
          ],
        ),

        // Field-specific options (Dishes / Items)
        if (el.isField && el.options.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (el.options.containsKey('show_seats'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:show_seats'),
                  label: const Text('Show seat / bag'),
                  selected: el.options['show_seats'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'show_seats': on})),
                ),
              if (el.options.containsKey('show_modifiers'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:show_modifiers'),
                  label: const Text('Show choices / modifiers'),
                  selected: el.options['show_modifiers'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'show_modifiers': on})),
                ),
              if (el.options.containsKey('show_notes'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:show_notes'),
                  label: const Text('Show kitchen notes'),
                  selected: el.options['show_notes'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'show_notes': on})),
                ),
              if (el.options.containsKey('show_discounts'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:show_discounts'),
                  label: const Text('Show dish discounts'),
                  selected: el.options['show_discounts'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'show_discounts': on})),
                ),
              if (el.options.containsKey('highlight_unpaid'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:highlight_unpaid'),
                  label: const Text('Highlight unpaid balance'),
                  selected: el.options['highlight_unpaid'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'highlight_unpaid': on})),
                ),
            ],
          ),
          if (el.options.containsKey('mod_size')) ...[
            const SizedBox(height: 8),
            Text('Choices & notes size', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final sz in textSizeLabels.keys)
                  ChoiceChip(
                    key: ValueKey('mod-size:${el.id}:$sz'),
                    label: Text(textSizeLabels[sz]!),
                    selected: (el.options['mod_size'] ?? 'normal') == sz,
                    onSelected: (_) =>
                        _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'mod_size': sz})),
                  ),
              ],
            ),
          ],
        ],

        // 2D Barcode controls
        if (el.kind == 'barcode_2d') ...[
          const SizedBox(height: 12),
          Text('QR / barcode option', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(:key, :value) in barcodePresetLabels.entries)
                ChoiceChip(
                  key: ValueKey('barcode-preset:${el.id}:$key'),
                  label: Text(value),
                  selected: el.barcodePreset == key,
                  onSelected: (_) => _applyBarcodePreset(profile, el, key),
                ),
            ],
          ),
          if (el.usesDeliveryAddress) ...[
            const SizedBox(height: 6),
            Text(
              'Opens the customer’s delivery address in Maps when scanned (automatically skipped on non-delivery orders).',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 10),
          Text('Barcode format', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(:key, :value) in symbologyLabels.entries)
                ChoiceChip(
                  key: ValueKey('sym:${el.id}:$key'),
                  label: Text(value),
                  selected: el.symbology == key,
                  onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(symbology: key)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _SyncedTextField(
            fieldKey: ValueKey('barcode-data:${el.id}'),
            value: el.data,
            decoration: const InputDecoration(
              labelText: 'Barcode URL or content',
              hintText: '{maps_url} or https://pay.example/{order_id}?due={due}',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (val) => _updateElement(el.id, (c) => c.copyWith(data: val)),
          ),
          const SizedBox(height: 8),
          _placeholderChips(loaded, (tok) => _updateElement(el.id, (c) => c.copyWith(data: '${c.data}$tok'))),
          const SizedBox(height: 10),
          _SyncedTextField(
            fieldKey: ValueKey('barcode-caption:${el.id}'),
            value: el.caption,
            decoration: const InputDecoration(
              labelText: 'Caption under barcode (optional)',
              hintText: 'Directions: {address}',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (val) => _updateElement(el.id, (c) => c.copyWith(caption: val)),
          ),
        ],

        // Logo controls
        if (el.kind == 'logo') ...[
          const SizedBox(height: 12),
          Text('Logo image', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final lg in _logos)
                ChoiceChip(
                  key: ValueKey('pick-logo:${el.id}:${lg.id}'),
                  label: Text(lg.name),
                  selected: el.logoId == lg.id || (el.logoId.isEmpty && _logos.first.id == lg.id),
                  onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(logoId: lg.id)),
                ),
              ActionChip(
                key: ValueKey('new-logo:${el.id}'),
                avatar: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('Add logo…'),
                onPressed: () async {
                  final created = await _openLogoCreator();
                  if (created != null && mounted) {
                    _updateElement(el.id, (c) => c.copyWith(logoId: created.id));
                  }
                },
              ),
            ],
          ),
        ],

        // Custom text controls
        if (el.kind == 'custom_text') ...[
          const SizedBox(height: 12),
          _SyncedTextField(
            fieldKey: ValueKey('custom-text:${el.id}'),
            value: el.text,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Printed lines', border: OutlineInputBorder(), isDense: true),
            onChanged: (val) => _updateElement(el.id, (c) => c.copyWith(text: val)),
          ),
          const SizedBox(height: 8),
          _placeholderChips(loaded, (tok) => _updateElement(el.id, (c) => c.copyWith(text: '${c.text}$tok'))),
        ],

        // Tip guide controls
        if (el.kind == 'tip_guide') ...[
          const SizedBox(height: 12),
          Text('Suggested percentages', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final pct in const [15, 18, 20, 22, 25, 30])
                FilterChip(
                  key: ValueKey('tip-pct:${el.id}:$pct'),
                  label: Text('$pct%'),
                  selected: el.percents.contains(pct),
                  onSelected: (on) {
                    final next = [
                      for (final p in const [15, 18, 20, 22, 25, 30])
                        if (p == pct ? on : el.percents.contains(p)) p,
                    ];
                    _updateElement(el.id, (c) => c.copyWith(percents: next));
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Before tax'),
                selected: el.tipBase == 'before_tax',
                onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(tipBase: 'before_tax')),
              ),
              ChoiceChip(
                label: const Text('After tax'),
                selected: el.tipBase == 'after_tax',
                onSelected: (_) => _updateElement(el.id, (c) => c.copyWith(tipBase: 'after_tax')),
              ),
              FilterChip(
                label: const Text('Tip & total lines'),
                selected: el.tipLine,
                onSelected: (on) => _updateElement(el.id, (c) => c.copyWith(tipLine: on)),
              ),
              FilterChip(
                label: const Text('Signature line'),
                selected: el.signatureLine,
                onSelected: (on) => _updateElement(el.id, (c) => c.copyWith(signatureLine: on)),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _applyBarcodePreset(LayoutProfile profile, LayoutElement el, String preset) {
    switch (preset) {
      case 'delivery_address':
        if (profile.docType == 'ticket' || profile.docType == 'bill') {
          _scenario = 'delivery';
        }
        _updateElement(el.id, (c) => c.copyWith(data: '{maps_url}', caption: 'Directions: {address}'));
      case 'pay_check':
        _updateElement(
          el.id,
          (c) => c.copyWith(data: 'https://pay.pos.local/{order_id}?due={due}', caption: 'Scan for order {short_id}'),
        );
      case 'order_lookup':
        _updateElement(el.id, (c) => c.copyWith(data: 'ORD:{order_id}', caption: 'Order #{order_no}'));
      case 'custom':
        if (el.barcodePreset != 'custom') {
          _updateElement(el.id, (c) => c.copyWith(data: 'https://', caption: ''));
        }
    }
  }

  Widget _placeholderChips(PrintLayoutsSettings loaded, void Function(String token) onInsert) {
    const fallback = [
      LayoutPlaceholder(token: '{address}', label: 'Delivery address', about: ''),
      LayoutPlaceholder(token: '{maps_url}', label: 'Delivery Maps link', about: ''),
      LayoutPlaceholder(token: '{order_no}', label: 'Order #', about: ''),
      LayoutPlaceholder(token: '{table}', label: 'Table', about: ''),
      LayoutPlaceholder(token: '{customer}', label: 'Customer', about: ''),
      LayoutPlaceholder(token: '{total}', label: 'Total', about: ''),
      LayoutPlaceholder(token: '{due}', label: 'Due', about: ''),
      LayoutPlaceholder(token: '{short_id}', label: 'Short ID', about: ''),
    ];
    final items = loaded.catalog.placeholders.isNotEmpty ? loaded.catalog.placeholders : fallback;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final p in items)
          ActionChip(
            visualDensity: VisualDensity.compact,
            label: Text('+ ${p.token}'),
            tooltip: p.about.isEmpty ? p.label : p.about,
            onPressed: () => onInsert(p.token),
          ),
      ],
    );
  }

  Widget _previewPane(BuildContext context, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pages = _currentPreviewPages(profile);
    final picked = _selectedTicket;
    final stationNames = _loaded?.stationNames ?? const <String, String>{};
    final scenarios = switch (profile.docType) {
      'ticket' => const [
        ('dine_in', 'Dine-in'),
        ('takeout', 'To-go bag'),
        ('delivery', 'Delivery'),
        ('bar', 'Bar tab'),
      ],
      'bill' => const [('unpaid', 'Unpaid bill'), ('paid', 'Paid receipt'), ('delivery', 'Delivery bill')],
      _ => const <(String, String)>[],
    };

    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Live paper preview · ${profile.paperWidth == '58mm' ? '58 mm' : '80 mm'}',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (code, label) in scenarios)
                      ChoiceChip(
                        key: ValueKey('scenario:$code'),
                        visualDensity: VisualDensity.compact,
                        label: Text(label),
                        selected: picked == null && _scenario == code,
                        onSelected: (sel) {
                          setState(() {
                            _selectedTicket = null;
                            _selectedTicketStation = null;
                            _hubPreviewPages = null;
                            _scenario = sel ? code : null;
                          });
                          _scheduleHubPreview();
                        },
                      ),
                    if (picked == null)
                      ActionChip(
                        key: const ValueKey('preview-existing-ticket'),
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.receipt_outlined, size: 16),
                        label: const Text('Existing ticket…'),
                        onPressed: _pickExistingTicket,
                      )
                    else
                      InputChip(
                        key: const ValueKey('preview-existing-ticket'),
                        visualDensity: VisualDensity.compact,
                        selected: true,
                        avatar: const Icon(Icons.receipt_outlined, size: 16),
                        label: Text('Ticket: ${picked.title}'),
                        deleteButtonTooltipMessage: 'Back to sample paper',
                        onPressed: _pickExistingTicket,
                        onDeleted: _clearExistingTicket,
                      ),
                  ],
                ),
                if (picked != null && profile.docType == 'ticket' && picked.stations.length > 1) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        key: const ValueKey('preview-station:all'),
                        visualDensity: VisualDensity.compact,
                        label: const Text('All stations'),
                        selected: _selectedTicketStation == null,
                        onSelected: (_) {
                          setState(() => _selectedTicketStation = null);
                          _scheduleHubPreview(immediate: true);
                        },
                      ),
                      for (final st in picked.stations)
                        ChoiceChip(
                          key: ValueKey('preview-station:$st'),
                          visualDensity: VisualDensity.compact,
                          label: Text(stationNames[st] ?? st),
                          selected: _selectedTicketStation == st,
                          onSelected: (_) {
                            setState(() => _selectedTicketStation = st);
                            _scheduleHubPreview(immediate: true);
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: PaperView(key: const ValueKey('layout-live-paper'), pages: pages, width: 340),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncedTextField extends StatefulWidget {
  const _SyncedTextField({
    required this.fieldKey,
    required this.value,
    required this.decoration,
    required this.onChanged,
    this.minLines = 1,
    this.maxLines = 1,
  });

  final Key fieldKey;
  final String value;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;
  final int minLines;
  final int maxLines;

  @override
  State<_SyncedTextField> createState() => _SyncedTextFieldState();
}

class _SyncedTextFieldState extends State<_SyncedTextField> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _SyncedTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _ctrl.text) {
      _ctrl.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: _ctrl,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      decoration: widget.decoration,
      onChanged: widget.onChanged,
    );
  }
}
