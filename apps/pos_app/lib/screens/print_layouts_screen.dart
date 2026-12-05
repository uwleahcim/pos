import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../print_layouts.dart';
import '../print_log.dart';
import '../print_sizes.dart';
import '../restaurant.dart';
import 'comes_over.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'paper_feed.dart';
import 'paper_view.dart';
import 'print_layouts_dialogs.dart';
import 'restaurant_details_screen.dart';
import 'save_bar.dart';
import 'text_size_picker.dart';
import 'theme.dart';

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
  /// How round a row of the editor is, whichever kind it is and whether or not it is the one worked on.
  static const _rowRadius = 16.0;

  PrintLayoutsSettings? _loaded;
  String? _loadError;
  List<LayoutProfile> _profiles = [];
  List<LayoutLogo> _logos = [];
  String _savedSnapshot = '';

  /// What a sample says of the restaurant: as the hub read it out, or as it was just saved from here.
  RestaurantDetails? _restaurant;

  String _selectedDocType = 'ticket'; // ticket | bill | pack | labels
  String? _selectedProfileId;
  bool _rulesExpanded = false;
  String? _expandedElementId;
  String? _lastFocusedElementId;
  String? _justInsertedElementId;
  final GlobalKey _insertedAnchorKey = GlobalKey();
  String? _draggingElementId;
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

  LayoutProfile? _defaultProfileOf(String docType) =>
      _profiles.where((p) => p.docType == docType && p.isDefault).firstOrNull ??
      _profiles.where((p) => p.docType == docType).firstOrNull;

  List<LayoutProfile> _overridesOf(String docType) => [
    for (final p in _profiles)
      if (p.docType == docType && !p.isDefault) p,
  ];

  LayoutProfile? get _activeProfile {
    if (_profiles.isEmpty) return null;
    return _profiles.where((p) => p.id == _selectedProfileId).firstOrNull ??
        _defaultProfileOf(_selectedDocType) ??
        _profiles.first;
  }

  bool _isProfileCustomized(PrintLayoutsSettings loaded, LayoutProfile profile) {
    final matchedById = loaded.defaults.where((d) => d.id == profile.id).firstOrNull;
    if (matchedById == null && !profile.isDefault) return true;
    final std = matchedById ?? loaded.defaults.where((d) => d.docType == profile.docType && d.isDefault).firstOrNull;
    if (profile.paperWidth != (std?.paperWidth ?? '80mm')) return true;
    if (std == null) return false;
    final stdJson = jsonEncode([for (final e in std.elements) e.toJson()]);
    final curJson = jsonEncode([for (final e in profile.elements) e.toJson()]);
    return stdJson != curJson;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialDocType case final dt? when docTypeLabels.containsKey(dt)) {
      _selectedDocType = dt;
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

  void _updateProfileById(String profileId, LayoutProfile Function(LayoutProfile current) edit) {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    final next = edit(_profiles[idx]);
    setState(() {
      _profiles = [..._profiles]..[idx] = next;
      _problems = const [];
      if (profileId == _selectedProfileId && _selectedTicket == null) {
        _hubPreviewPages = null;
      }
    });
    if (profileId == _selectedProfileId) _scheduleHubPreview();
  }

  void _updateActiveProfile(LayoutProfile next, {String? focusElementId}) {
    final idx = _profiles.indexWhere((p) => p.id == next.id);
    if (idx < 0) return;
    setState(() {
      _profiles = [..._profiles]..[idx] = next;
      _problems = const [];
      if (focusElementId != null) _lastFocusedElementId = focusElementId;
      if (_selectedTicket == null) _hubPreviewPages = null;
    });
    _scheduleHubPreview();
  }

  void _updateElement(String elementId, LayoutElement Function(LayoutElement current) edit) {
    final profile = _activeProfile;
    if (profile == null) return;
    _updateActiveProfile(profile.updateElementById(elementId, edit), focusElementId: elementId);
  }

  void _moveElement(int from, int to) {
    final profile = _activeProfile;
    if (profile == null) return;
    if (from < 0 || from >= profile.elements.length || to < 0 || to >= profile.elements.length || from == to) return;
    final list = [...profile.elements];
    final moved = list.removeAt(from);
    list.insert(to, moved);
    _updateActiveProfile(profile.copyWith(elements: list), focusElementId: moved.id);
  }

  String? _neighborBeforeRemove(LayoutProfile profile, String elementId) {
    final topIdx = profile.elements.indexWhere((e) => e.id == elementId);
    if (topIdx >= 0) {
      if (topIdx > 0) return profile.elements[topIdx - 1].id;
      if (topIdx + 1 < profile.elements.length) return profile.elements[topIdx + 1].id;
      return null;
    }
    for (final el in profile.elements) {
      if (el.isBox) {
        final si = el.elements.indexWhere((s) => s.id == elementId);
        if (si >= 0) {
          if (si > 0) return el.elements[si - 1].id;
          if (si + 1 < el.elements.length) return el.elements[si + 1].id;
          return el.id;
        }
      } else if (el.isGrid) {
        if (el.cells.any((c) => c.elements.any((s) => s.id == elementId))) {
          return el.id;
        }
      }
    }
    return null;
  }

  void _removeElement(String elementId) {
    final profile = _activeProfile;
    if (profile == null) return;
    final fallbackFocus = _lastFocusedElementId == elementId
        ? _neighborBeforeRemove(profile, elementId)
        : _lastFocusedElementId;
    if (_expandedElementId == elementId) _expandedElementId = null;
    if (_justInsertedElementId == elementId) _justInsertedElementId = null;
    _lastFocusedElementId = fallbackFocus;
    _updateActiveProfile(profile.removeCustomElement(elementId));
  }

  void _cacheStepBarcodes(Iterable<PaperStep> steps) {
    for (final step in steps) {
      if (step.kind == 'barcode' && step.bits.isNotEmpty) {
        _barcodeCache['${step.sym}:${step.graphicSize}:${step.effectiveAlign}:${step.text}'] = step;
      } else if (step.kind == 'grid') {
        for (final cell in step.cells) {
          _cacheStepBarcodes(cell.steps);
        }
      } else if (step.kind == 'box') {
        _cacheStepBarcodes(step.steps);
      }
    }
  }

  String _previewRequestKey(LayoutProfile profile) => jsonEncode({
    'p': profile.toJson(),
    'l': [for (final l in _logos) l.toJson()],
    's': _scenario,
    'o': _selectedTicket?.orderId,
    'st': _selectedTicketStation,
    'r': _restaurant?.toJson(),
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
            _cacheStepBarcodes(page);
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
    return buildInstantPreview(
      profile,
      _logos,
      scenario: _scenario,
      cachedBarcodes: _barcodeCache,
      restaurant: _restaurant,
    );
  }

  /// The restaurant's details, from a field that prints one of them: typed and saved on their own page,
  /// over the editor, which keeps what is being laid out. The sample then says what was saved.
  Future<void> _openRestaurantDetails() async {
    final saved = await Navigator.of(context).push<RestaurantDetails>(
      PosPageRoute(
        builder: (_) => RestaurantDetailsScreen(api: widget.api, token: widget.token),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() {
      _restaurant = saved;
      if (_selectedTicket == null) _hubPreviewPages = null;
    });
    _scheduleHubPreview(immediate: true);
  }

  /// Under a field that prints one of the restaurant's details: a word when the sample's restaurant is made
  /// up or the detail is empty (it prints nothing then), and the way to where the details are typed.
  List<Widget> _restaurantNote(BuildContext context, LayoutElement el) {
    final place = _restaurant;
    if (place == null) return const []; // a hub older than the details: its fields say what they print
    final theme = Theme.of(context);
    final typed = switch (el.field) {
      'restaurant_name' => place.name,
      'restaurant_address' => place.address.join(),
      'restaurant_phone' => place.phone,
      'restaurant_fax' => place.fax,
      'restaurant_email' => place.email,
      'restaurant_website' => place.website,
      _ => place.hours.join(),
    };
    final word = place.madeUp
        ? 'The sample shows a made-up restaurant: yours has no details yet.'
        : typed.isEmpty
        ? 'Nothing is typed for it yet, so it prints nothing.'
        : null;
    return [
      if (word != null) ...[
        Text(
          word,
          key: ValueKey('restaurant-note:${el.id}'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
      ],
      ActionChip(
        key: ValueKey('restaurant-open:${el.id}'),
        avatar: const Icon(Icons.storefront_outlined, size: 18),
        label: const Text('Restaurant details…'),
        onPressed: _openRestaurantDetails,
      ),
      const SizedBox(height: 10),
    ];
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

  Future<LayoutElement?> _buildNewElement(LayoutProfile profile, String kind) async {
    final actualKind = kind == 'barcode_delivery' ? 'barcode_2d' : kind;
    final uid = '$actualKind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    if (kind == 'grid_row') {
      return LayoutElement(
        id: uid,
        kind: 'grid_row',
        cells: [
          LayoutGridCell(id: '$uid-c1', flex: 6),
          LayoutGridCell(id: '$uid-c2', flex: 6),
        ],
      );
    }
    if (kind == 'box') {
      return LayoutElement(id: uid, kind: 'box', style: 'solid', margin: 12, padding: 12);
    }
    if (kind == 'logo') {
      var logo = _logos.firstOrNull;
      if (logo == null) {
        logo = await _openLogoCreator();
        if (logo == null || !mounted) return null;
      }
      return LayoutElement(id: uid, kind: 'logo', logoId: logo.id, size: 'medium', align: 'center');
    }
    if (kind == 'barcode_delivery' ||
        (kind == 'barcode_2d' && (profile.match.orderTypes.contains('delivery') || _scenario == 'delivery'))) {
      if (profile.docType == 'ticket' || profile.docType == 'bill') {
        _scenario = 'delivery';
      }
      return LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: '{maps_url}',
        caption: 'Directions: {address}',
        size: 'medium',
        align: 'center',
      );
    }
    if (kind == 'barcode_2d') {
      final defaultData = profile.docType == 'bill' ? 'https://pay.pos.local/{order_id}?due={due}' : 'ORD:{order_id}';
      final defaultCap = profile.docType == 'bill' ? 'Scan for order {short_id}' : 'Order #{order_no}';
      return LayoutElement(
        id: uid,
        kind: 'barcode_2d',
        symbology: 'qr',
        data: defaultData,
        caption: defaultCap,
        size: 'medium',
        align: 'center',
      );
    }
    if (kind == 'custom_text') {
      return LayoutElement(
        id: uid,
        kind: 'custom_text',
        text: profile.docType == 'bill' ? 'Follow us @goldendragon' : '*** CHECK ALLERGIES ***',
        size: 'normal',
        bold: profile.docType != 'bill',
        align: 'center',
      );
    }
    if (kind == 'tip_guide') {
      return LayoutElement(
        id: uid,
        kind: 'tip_guide',
        percents: const [18, 20, 25],
        tipBase: 'before_tax',
        tipLine: true,
        signatureLine: false,
        size: 'normal',
        align: 'center',
      );
    }
    if (kind == 'divider') {
      return LayoutElement(id: uid, kind: 'divider', style: 'dashed');
    }
    return LayoutElement(id: uid, kind: 'spacer', lines: 1);
  }

  String _insertionHintFor(PrintLayoutsSettings loaded, LayoutProfile profile, String? focusId) {
    if (focusId != null) {
      final topIdx = profile.elements.indexWhere((e) => e.id == focusId);
      if (topIdx >= 0) {
        final el = profile.elements[topIdx];
        final label = el.isGrid
            ? '${el.cells.length}-column 2D row'
            : el.isBox
            ? 'Bounding box'
            : _elementTitle(loaded, profile.docType, el);
        return 'Inserts below "$label"';
      }
      for (final el in profile.elements) {
        if (el.isBox) {
          final subIdx = el.elements.indexWhere(
            (s) => s.id == focusId || (s.isGrid && s.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))),
          );
          if (subIdx >= 0) {
            final sub = el.elements[subIdx];
            final label = sub.isGrid
                ? '${sub.cells.length}-column 2D row'
                : _elementTitle(loaded, profile.docType, sub);
            return 'Inserts inside bounding box below "$label"';
          }
        } else if (el.isGrid) {
          for (final c in el.cells) {
            for (final leaf in c.elements) {
              if (leaf.id == focusId) {
                return 'Inserts below row containing "${_elementTitle(loaded, profile.docType, leaf)}"';
              }
            }
          }
        }
      }
    }
    return 'Inserts at top of paper · Tap any item first to insert below it';
  }

  LayoutProfile _insertElementAtFocus(LayoutProfile profile, LayoutElement added, String? focusId) {
    if (focusId != null) {
      final topIdx = profile.elements.indexWhere((e) => e.id == focusId);
      if (topIdx >= 0) {
        final next = [...profile.elements]..insert(topIdx + 1, added);
        return profile.copyWith(elements: next);
      }
      for (final (idx, el) in profile.elements.indexed) {
        if (el.isBox) {
          final subIdx = el.elements.indexWhere(
            (s) => s.id == focusId || (s.isGrid && s.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))),
          );
          if (subIdx >= 0) {
            if (added.isBox) {
              final next = [...profile.elements]..insert(idx + 1, added);
              return profile.copyWith(elements: next);
            }
            final nextBoxItems = [...el.elements]..insert(subIdx + 1, added);
            final next = [...profile.elements]..[idx] = el.copyWith(elements: nextBoxItems);
            return profile.copyWith(elements: next);
          }
        } else if (el.isGrid) {
          if (el.cells.any((c) => c.elements.any((leaf) => leaf.id == focusId))) {
            final next = [...profile.elements]..insert(idx + 1, added);
            return profile.copyWith(elements: next);
          }
        }
      }
    }
    return profile.copyWith(elements: [added, ...profile.elements]);
  }

  void _scrollInsertedIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _insertedAnchorKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Widget _wrapInsertedAnchor(String elementId, Widget child) {
    if (_justInsertedElementId != elementId) return child;
    return KeyedSubtree(key: _insertedAnchorKey, child: child);
  }

  Future<void> _addElement({String? afterElementId}) async {
    final profile = _activeProfile;
    final loaded = _loaded;
    if (profile == null || loaded == null) return;
    final targetFocusId = afterElementId ?? _lastFocusedElementId;
    final hint = _insertionHintFor(loaded, profile, targetFocusId);
    final kind = await showDialog<String>(
      context: context,
      builder: (_) => AddLayoutElementDialog(docType: profile.docType, insertionHint: hint),
    );
    if (kind == null || !mounted) return;
    final curProfile = _activeProfile ?? profile;
    final added = await _buildNewElement(curProfile, kind);
    if (added == null || !mounted) return;

    final updated = _insertElementAtFocus(_activeProfile ?? curProfile, added, targetFocusId);
    setState(() {
      _expandedElementId = added.id;
      _justInsertedElementId = added.id;
    });
    _updateActiveProfile(updated, focusElementId: added.id);
    _scrollInsertedIntoView();
  }

  void _splitElementSideBySide(LayoutProfile profile, String elementId) {
    final idx = profile.elements.indexWhere((e) => e.id == elementId);
    if (idx < 0 || profile.elements[idx].isGrid || profile.elements[idx].isBox) return;
    // Pair with the next non-grid, non-box element below (or above if at the very end).
    LayoutElement? neighbor;
    var neighborAfter = true;
    for (var i = idx + 1; i < profile.elements.length; i++) {
      if (!profile.elements[i].isGrid && !profile.elements[i].isBox) {
        neighbor = profile.elements[i];
        neighborAfter = true;
        break;
      }
    }
    if (neighbor == null) {
      for (var i = idx - 1; i >= 0; i--) {
        if (!profile.elements[i].isGrid && !profile.elements[i].isBox) {
          neighbor = profile.elements[i];
          neighborAfter = false;
          break;
        }
      }
    }
    if (neighbor != null) {
      final next = neighborAfter
          ? profile.placeSideBySide(neighbor.id, elementId, placeBefore: false)
          : profile.placeSideBySide(elementId, neighbor.id, placeBefore: false);
      _updateActiveProfile(next, focusElementId: elementId);
    } else {
      final uid = 'grid-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      final row = LayoutElement(
        id: uid,
        kind: 'grid_row',
        cells: [
          LayoutGridCell(id: '$uid-c1', flex: 6, elements: [profile.elements[idx]]),
          LayoutGridCell(id: '$uid-c2', flex: 6),
        ],
      );
      final list = [...profile.elements]..[idx] = row;
      setState(() => _expandedElementId = row.id);
      _updateActiveProfile(profile.copyWith(elements: list), focusElementId: row.id);
    }
  }

  List<LayoutElement> _collectMovableLeaves(List<LayoutElement> list, {String? excludeCellId}) {
    final out = <LayoutElement>[];
    for (final el in list) {
      if (el.isBox) {
        out.addAll(_collectMovableLeaves(el.elements, excludeCellId: excludeCellId));
      } else if (el.isGrid) {
        for (final c in el.cells) {
          if (c.id != excludeCellId) {
            out.addAll(_collectMovableLeaves(c.elements, excludeCellId: excludeCellId));
          }
        }
      } else {
        out.add(el);
      }
    }
    return out;
  }

  Future<void> _pickForColumn(PrintLayoutsSettings loaded, LayoutProfile profile, String gridId, String cellId) async {
    final movable = _collectMovableLeaves(profile.elements, excludeCellId: cellId);
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => PickColumnElementDialog(
        movableElements: movable,
        titleOf: (el) => _elementTitle(loaded, profile.docType, el),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.startsWith('move:')) {
      final targetId = choice.substring(5);
      final movedEl = profile.findElement(targetId);
      if (movedEl != null) _ensureElementScenario(profile, movedEl);
      _updateActiveProfile(profile.stackInCell(targetId, gridId, cellId), focusElementId: targetId);
    } else if (choice.startsWith('new:')) {
      final kind = choice.substring(4);
      final created = await _buildNewElement(profile, kind);
      if (created == null || !mounted) return;
      final next = profile.updateElementById(gridId, (grid) {
        return grid.copyWith(
          cells: [
            for (final c in grid.cells) c.id == cellId ? c.copyWith(elements: [...c.elements, created]) : c,
          ],
        );
      });
      setState(() {
        _expandedElementId = created.id;
        _justInsertedElementId = created.id;
      });
      _updateActiveProfile(next, focusElementId: created.id);
      _scrollInsertedIntoView();
    }
  }

  Future<void> _pickForBox(PrintLayoutsSettings loaded, LayoutProfile profile, String boxId) async {
    final movable = <LayoutElement>[];
    for (final el in profile.elements) {
      if (el.id == boxId) continue;
      if (el.isBox) {
        for (final sub in el.elements) {
          if (!sub.isBox) movable.add(sub);
        }
      } else {
        movable.add(el);
        if (el.isGrid) {
          for (final c in el.cells) {
            for (final sub in c.elements) {
              if (!sub.isBox) movable.add(sub);
            }
          }
        }
      }
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => PickColumnElementDialog(
        movableElements: movable,
        dialogTitle: 'Place in bounding box',
        newSectionLabel: 'New element inside this box',
        moveSectionLabel: 'Move an existing field or row into this box',
        allowGridRow: true,
        titleOf: (el) {
          if (el.isGrid) {
            final names = [
              for (final c in el.cells)
                for (final s in c.elements) _elementTitle(loaded, profile.docType, s),
            ];
            return names.isEmpty ? '${el.cells.length}-column 2D row' : '2D row: ${names.join(' · ')}';
          }
          return _elementTitle(loaded, profile.docType, el);
        },
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.startsWith('move:')) {
      final targetId = choice.substring(5);
      final movedEl = profile.findElement(targetId);
      if (movedEl != null) _ensureElementScenario(profile, movedEl);
      _updateActiveProfile(profile.putInBox(targetId, boxId), focusElementId: targetId);
    } else if (choice.startsWith('new:')) {
      final kind = choice.substring(4);
      final created = await _buildNewElement(profile, kind);
      if (created == null || !mounted) return;
      final next = profile.updateElementById(boxId, (box) => box.copyWith(elements: [...box.elements, created]));
      setState(() {
        _expandedElementId = created.id;
        _justInsertedElementId = created.id;
      });
      _updateActiveProfile(next, focusElementId: created.id);
      _scrollInsertedIntoView();
    }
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

  Widget _badgePill(BuildContext context, String label, {required Color bg, required Color fg}) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700, fontSize: 10.5),
      ),
    );
  }

  Widget _profileOrganizerCard(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final defaultProfile = _defaultProfileOf(_selectedDocType);
    final overrides = _overridesOf(_selectedDocType);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A. Default base layout (always listed first so the fallback hierarchy is obvious)
            if (defaultProfile != null) ...[
              Builder(
                builder: (context) {
                  final selected = defaultProfile.id == profile.id;
                  final customized = _isProfileCustomized(loaded, defaultProfile);
                  final baseDesc = defaultProfile.match.describe(
                    docType: defaultProfile.docType,
                    isDefault: true,
                    stationNames: loaded.stationNames,
                  );
                  return Material(
                    color: selected ? scheme.secondaryContainer.withAlpha(140) : scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      key: ValueKey('profile:${defaultProfile.id}'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _selectProfile(defaultProfile),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? scheme.primary : scheme.outlineVariant,
                            width: selected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                              size: 19,
                              color: selected ? scheme.primary : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        defaultProfile.name,
                                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                      _badgePill(
                                        context,
                                        'DEFAULT',
                                        bg: scheme.primaryContainer,
                                        fg: scheme.onPrimaryContainer,
                                      ),
                                      if (customized)
                                        _badgePill(
                                          context,
                                          'Customized',
                                          bg: scheme.tertiaryContainer,
                                          fg: scheme.onTertiaryContainer,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    overrides.isEmpty
                                        ? baseDesc
                                        : '$baseDesc · Used whenever no override below matches',
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],

            // B. Conditional overrides (evaluated #1, #2, … before falling back to Default)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Overrides for specific orders', style: theme.textTheme.labelLarge),
                      Text(
                        overrides.isEmpty
                            ? 'Optional — add one if specific orders or stations need their own layout.'
                            : 'Checked in order (#1 first) before falling back to ${defaultProfile?.name ?? 'Default'}.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ActionChip(
                  key: const ValueKey('layout-profile-add'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.add, size: 17),
                  label: const Text('New profile'),
                  onPressed: _addProfile,
                ),
              ],
            ),
            if (overrides.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final (oi, ov) in overrides.indexed)
                Builder(
                  builder: (context) {
                    final selected = ov.id == profile.id;
                    final customized = _isProfileCustomized(loaded, ov);
                    final canEditRules = ov.docType == 'ticket' || ov.docType == 'bill';
                    return Container(
                      margin: EdgeInsets.only(top: oi == 0 ? 0 : 6),
                      decoration: BoxDecoration(
                        color: selected ? scheme.secondaryContainer.withAlpha(110) : scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? scheme.primary : scheme.outlineVariant,
                          width: selected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            key: ValueKey('profile:${ov.id}'),
                            borderRadius: BorderRadius.vertical(
                              top: const Radius.circular(10),
                              bottom: Radius.circular(selected && canEditRules && _rulesExpanded ? 0 : 10),
                            ),
                            onTap: () => _selectProfile(ov),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                              child: Row(
                                children: [
                                  Icon(
                                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                                    size: 19,
                                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            _badgePill(
                                              context,
                                              '#${oi + 1}',
                                              bg: scheme.surfaceContainerHighest,
                                              fg: scheme.onSurfaceVariant,
                                            ),
                                            Text(
                                              ov.name,
                                              style: theme.textTheme.bodyMedium?.copyWith(
                                                fontWeight: FontWeight.w600,
                                                color: ov.enabled ? null : scheme.outline,
                                              ),
                                            ),
                                            if (!ov.enabled)
                                              _badgePill(
                                                context,
                                                'Off',
                                                bg: scheme.surfaceContainerHighest,
                                                fg: scheme.outline,
                                              )
                                            else if (customized)
                                              _badgePill(
                                                context,
                                                'Customized',
                                                bg: scheme.tertiaryContainer,
                                                fg: scheme.onTertiaryContainer,
                                              )
                                            else
                                              _badgePill(
                                                context,
                                                'Standard',
                                                bg: scheme.surfaceContainerHighest,
                                                fg: scheme.onSurfaceVariant,
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          ov.match.describe(
                                            docType: ov.docType,
                                            isDefault: false,
                                            stationNames: loaded.stationNames,
                                          ),
                                          style: theme.textTheme.bodySmall?.copyWith(
                                            color: ov.enabled ? scheme.onSurfaceVariant : scheme.outline,
                                          ),
                                        ),
                                        if (selected && canEditRules)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 4),
                                            child: ActionChip(
                                              key: const ValueKey('toggle-match-rules'),
                                              visualDensity: VisualDensity.compact,
                                              avatar: const Icon(Icons.tune_outlined, size: 15),
                                              label: Text(_rulesExpanded ? 'Hide matching rules' : 'Edit when used'),
                                              onPressed: () => setState(() => _rulesExpanded = !_rulesExpanded),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    key: selected
                                        ? const ValueKey('profile-enabled')
                                        : ValueKey('override-enabled:${ov.id}'),
                                    value: ov.enabled,
                                    onChanged: (on) => _updateProfileById(ov.id, (cur) => cur.copyWith(enabled: on)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Unfold(
                            open: selected && canEditRules && _rulesExpanded,
                            builder: (context) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: _matchRulesEditor(context, loaded, ov),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],

            // C. Paper roll width for the active profile
            const Divider(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Paper width (${profile.name}):', style: theme.textTheme.labelLarge),
                Wrap(
                  key: const ValueKey('layout-paper-width'),
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('paper-width:80mm'),
                      visualDensity: VisualDensity.compact,
                      label: const Text('80 mm (standard)'),
                      selected: profile.paperWidth == '80mm',
                      onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '80mm')),
                    ),
                    ChoiceChip(
                      key: const ValueKey('paper-width:58mm'),
                      visualDensity: VisualDensity.compact,
                      label: const Text('58 mm (narrow)'),
                      selected: profile.paperWidth == '58mm',
                      onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '58mm')),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _editorList(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insertHint = _insertionHintFor(loaded, profile, _lastFocusedElementId);

    return ListView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(2400),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        DragTarget<String>(
          key: const ValueKey('drop-top-edge'),
          onWillAcceptWithDetails: (d) => profile.elements.isNotEmpty && d.data != profile.elements.first.id,
          onAcceptWithDetails: (d) => _updateActiveProfile(
            profile.moveToFullWidthRow(d.data, beforeRowId: profile.elements.firstOrNull?.id),
            focusElementId: d.data,
          ),
          builder: (context, candidates, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Dedicated Paper Type tabs (4 intuitive paper families)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (code, icon, label) in const [
                    ('ticket', Icons.restaurant_menu_outlined, 'Kitchen & bar tickets'),
                    ('bill', Icons.receipt_long_outlined, 'Bills & receipts'),
                    ('pack', Icons.checklist_outlined, 'Pack sheets'),
                    ('labels', Icons.label_outline, 'Bag labels'),
                  ])
                    ChoiceChip(
                      key: ValueKey('family:$code'),
                      avatar: Icon(icon, size: 17),
                      label: Text(label),
                      selected: _selectedDocType == code,
                      onSelected: (_) => _selectDocType(code),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              // 2. Structured Default layout + Priority-ordered Overrides + Paper width
              _profileOrganizerCard(context, loaded, profile),
              const SizedBox(height: 14),

              // 3. 2D Grid & elements header + Focus-aware Add element button
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('2D layout grid & fields · ${profile.name}', style: theme.textTheme.titleMedium),
                        Text(
                          'Drag up or down to reorder rows, or drag onto the left or right side of any row to place fields side by side.',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          key: const ValueKey('layout-insert-hint'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.south_east, size: 14, color: scheme.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                insertHint,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('layout-element-add'),
                    onPressed: () => _addElement(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add element'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (candidates.isNotEmpty)
                Container(
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                ),
            ],
          ),
        ),
        for (var idx = 0; idx < profile.elements.length; idx++)
          _canvasRow(context, loaded, profile, profile.elements[idx], idx, profile.elements.length),
        DragTarget<String>(
          key: const ValueKey('drop-bottom-edge'),
          onWillAcceptWithDetails: (d) => profile.elements.isNotEmpty && d.data != profile.elements.last.id,
          onAcceptWithDetails: (d) => _updateActiveProfile(profile.moveToFullWidthRow(d.data), focusElementId: d.data),
          builder: (context, candidates, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: _draggingElementId != null ? 36 : 8,
            alignment: Alignment.center,
            decoration: candidates.isNotEmpty
                ? BoxDecoration(
                    color: scheme.primaryContainer.withAlpha(140),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.primary, width: 1.5),
                  )
                : null,
            child: candidates.isNotEmpty
                ? Text(
                    'Move to bottom full-width row',
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onPrimaryContainer),
                  )
                : null,
          ),
        ),
      ],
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
        Text('Order types (none picked = any)', style: theme.textTheme.labelLarge),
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
            Text('Stations (none picked = all stations)', style: theme.textTheme.labelLarge),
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
          Text('Ticket kinds (none picked = all)', style: theme.textTheme.labelLarge),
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

  static const _twoColumnFields = {
    'items',
    'subtotal',
    'discounts',
    'service_charges',
    'tax',
    'total',
    'payments',
    'ticket_meta',
    'order_info',
    'server_date',
    'subtotal_tax',
  };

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
    if (profile.docType == 'bill') {
      switch (el.field) {
        case 'delivery_info' ||
            'delivery_banner' ||
            'delivery_address' ||
            'delivery_note' ||
            'channel' ||
            'service_charges':
          if (cur != 'delivery') needed = 'delivery';
        case 'customer_phone':
          if (cur != 'delivery' && el.options['all_orders'] != true) needed = 'delivery';
      }
    } else if (profile.docType == 'ticket') {
      switch (el.field) {
        case 'delivery_address' || 'customer_phone' || 'delivery_note':
          if (cur != 'delivery') needed = 'delivery';
        case 'order_banner' || 'order_number' || 'customer_name':
          if (cur == 'dine_in') needed = 'takeout';
        case 'promised_time' || 'payment_status' || 'bag_items' || 'channel':
          if (cur != 'takeout' && cur != 'delivery') needed = 'takeout';
        case 'table_name' || 'guest_count' || 'course':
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
      'box' => 'Bounding box',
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
      return '${textSizeLabel(el.size)}${el.bold ? ' · Bold' : ''}${first.isEmpty ? '' : ' · "$first"'}';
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
      textSizeLabel(el.size),
      if (el.bold) 'Bold',
      if (el.invert) 'Inverted',
      if (showAlign && el.align != 'left') el.align,
    ];
    return parts.join(' · ');
  }

  IconData _elementIcon(LayoutElement el) => switch (el.kind) {
    'grid_row' => Icons.view_column_outlined,
    'box' => Icons.crop_din_outlined,
    'barcode_2d' => el.usesDeliveryAddress ? Icons.pin_drop_outlined : Icons.qr_code_2_outlined,
    'logo' => Icons.image_outlined,
    'custom_text' => Icons.notes_outlined,
    'tip_guide' => Icons.percent_outlined,
    'divider' => Icons.horizontal_rule_outlined,
    'spacer' => Icons.expand_outlined,
    _ => el.field.endsWith('_rule') ? Icons.horizontal_rule_outlined : Icons.view_headline_outlined,
  };

  Widget _dragFeedback(BuildContext context, PrintLayoutsSettings loaded, String docType, LayoutElement el) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = el.isGrid
        ? '${el.cells.length}-column grid row'
        : el.isBox
        ? 'Bounding box'
        : _elementTitle(loaded, docType, el);
    return Transform.translate(
      offset: const Offset(-20, -20),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        color: scheme.surfaceContainerHigh,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_elementIcon(el), size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(
    BuildContext context,
    PrintLayoutsSettings loaded,
    String docType,
    LayoutElement el, {
    bool compact = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Draggable<String>(
      data: el.id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => setState(() {
        _draggingElementId = el.id;
        _lastFocusedElementId = el.id;
      }),
      onDragEnd: (_) => setState(() => _draggingElementId = null),
      onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
      feedback: _dragFeedback(context, loaded, docType, el),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Tooltip(
          message: (el.isGrid || el.isBox)
              ? 'Drag up or down'
              : 'Drag to reorder, drop into a bounding box, or drop beside a row for 2D columns',
          child: Padding(
            key: ValueKey('drag:${el.id}'),
            padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 4, vertical: compact ? 6 : 10),
            child: Icon(Icons.drag_indicator, size: compact ? 17 : 20, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }

  Widget _canvasRow(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    int index,
    int total,
  ) {
    final nextRowId = index + 1 < total ? profile.elements[index + 1].id : null;
    return _CanvasRowDropTarget(
      key: ValueKey('canvas-row:${row.id}'),
      rowId: row.id,
      isGridRow: row.isGrid || row.isBox,
      canSplitSideBySide: !row.isGrid && !row.isBox,
      canDragItemSplit: (draggedId) {
        final d = profile.findElement(draggedId);
        return d != null && !d.isGrid && !d.isBox && !row.isBox && (!row.isGrid || row.cells.length < 4);
      },
      onDropAbove: (draggedId) =>
          _updateActiveProfile(profile.moveToFullWidthRow(draggedId, beforeRowId: row.id), focusElementId: draggedId),
      onDropBelow: (draggedId) => _updateActiveProfile(
        profile.moveToFullWidthRow(draggedId, beforeRowId: nextRowId),
        focusElementId: draggedId,
      ),
      onDropLeftColumn: (draggedId) => _updateActiveProfile(
        profile.placeSideBySide(draggedId, row.id, placeBefore: true),
        focusElementId: draggedId,
      ),
      onDropRightColumn: (draggedId) => _updateActiveProfile(
        profile.placeSideBySide(draggedId, row.id, placeBefore: false),
        focusElementId: draggedId,
      ),
      child: row.isGrid
          ? _gridRowCard(context, loaded, profile, row, index, total)
          : row.isBox
          ? _boxCard(context, loaded, profile, row, index, total)
          : _elementCard(context, loaded, profile, row, index, total),
    );
  }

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
    final focused = _lastFocusedElementId == el.id;
    final showInlineSplit = MediaQuery.sizeOf(context).width >= 440;

    return _wrapInsertedAnchor(
      el.id,
      Card(
        key: ValueKey('element:${el.id}'),
        margin: const EdgeInsets.only(bottom: 6),
        // (the ring of the row worked on is drawn on the card's own edge: the card is no other shape for it)
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: focused
              ? BorderSide(color: scheme.primary.withAlpha(open ? 180 : 120), width: open ? 1.4 : 1.1)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() {
                final opening = !open;
                _lastFocusedElementId = el.id;
                _expandedElementId = opening ? el.id : null;
                if (opening) _ensureElementScenario(profile, el);
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, el),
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
                      child: LongPressDraggable<String>(
                        data: el.id,
                        dragAnchorStrategy: pointerDragAnchorStrategy,
                        onDragStarted: () => setState(() {
                          _draggingElementId = el.id;
                          _lastFocusedElementId = el.id;
                        }),
                        onDragEnd: (_) => setState(() => _draggingElementId = null),
                        onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
                        feedback: _dragFeedback(context, loaded, profile.docType, el),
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
                    if (showInlineSplit)
                      IconButton(
                        key: ValueKey('split:${el.id}'),
                        tooltip: 'Place side by side (2D columns)',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _splitElementSideBySide(profile, el.id),
                        icon: const Icon(Icons.view_column_outlined),
                      ),
                    if (!el.isField)
                      IconButton(
                        key: ValueKey('delete:${el.id}'),
                        tooltip: 'Remove element',
                        iconSize: 20,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _removeElement(el.id),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    FoldArrow(out: open, size: 20, color: scheme.onSurfaceVariant),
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
            // its settings come out from under its line, and go back the way they came (docs/motion.md)
            Unfold(
              open: open,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (!showInlineSplit)
                              ActionChip(
                                key: ValueKey('split:${el.id}'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.view_column_outlined, size: 16),
                                label: const Text('Split side by side'),
                                onPressed: () => _splitElementSideBySide(profile, el.id),
                              ),
                            ActionChip(
                              key: ValueKey('insert-below:${el.id}'),
                              visualDensity: VisualDensity.compact,
                              avatar: const Icon(Icons.playlist_add_outlined, size: 16),
                              label: const Text('Add element below'),
                              onPressed: () => _addElement(afterElementId: el.id),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _elementInspector(context, loaded, profile, el),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridRowCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    int index,
    int total, {
    String? parentBoxId,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rowOpen = _expandedElementId == row.id;
    final rowFocused = _lastFocusedElementId == row.id;
    final totalFlex = row.cells.fold<int>(0, (sum, c) => sum + c.flex.clamp(1, 12)).clamp(1, 96);
    final ratios = [for (final c in row.cells) '${((c.flex * 100) / totalFlex).round()}%'].join(' / ');

    LayoutElement? selectedNested;
    for (final c in row.cells) {
      for (final sub in c.elements) {
        if (sub.id == _expandedElementId) {
          selectedNested = sub;
          break;
        }
      }
    }

    final draggedCand = _draggingElementId == null ? null : profile.findElement(_draggingElementId!);
    final draggingLeaf =
        _draggingElementId != null &&
        _draggingElementId != row.id &&
        draggedCand != null &&
        !draggedCand.isGrid &&
        !draggedCand.isBox;

    return _wrapInsertedAnchor(
      row.id,
      Card(
        key: ValueKey('element:${row.id}'),
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: BorderSide(color: scheme.primary.withAlpha(rowFocused ? 170 : 90), width: rowFocused ? 1.4 : 1.0),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Grid row header bar
            InkWell(
              onTap: () => setState(() {
                _lastFocusedElementId = row.id;
                _expandedElementId = rowOpen ? null : row.id;
              }),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(_rowRadius)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, row),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('up:${row.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move grid row up',
                            onPressed: index > 0
                                ? () {
                                    if (parentBoxId != null) {
                                      _updateActiveProfile(
                                        profile.moveInBox(parentBoxId, index, index - 1),
                                        focusElementId: row.id,
                                      );
                                    } else {
                                      _moveElement(index, index - 1);
                                    }
                                  }
                                : null,
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                        ),
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('down:${row.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move grid row down',
                            onPressed: index < total - 1
                                ? () {
                                    if (parentBoxId != null) {
                                      _updateActiveProfile(
                                        profile.moveInBox(parentBoxId, index, index + 1),
                                        focusElementId: row.id,
                                      );
                                    } else {
                                      _moveElement(index, index + 1);
                                    }
                                  }
                                : null,
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.view_column_outlined, size: 19, color: row.enabled ? scheme.primary : scheme.outline),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${row.cells.length}-column 2D row · $ratios',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: row.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            row.enabled
                                ? '${gridBorderLabels[row.border] ?? row.border} · ${gridValignLabels[row.valign] ?? row.valign} align'
                                : 'Hidden',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (parentBoxId != null)
                      IconButton(
                        key: ValueKey('extract:${row.id}'),
                        tooltip: 'Move row out of bounding box',
                        iconSize: 18,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(
                          profile.moveToFullWidthRow(row.id, beforeRowId: parentBoxId),
                          focusElementId: row.id,
                        ),
                        icon: const Icon(Icons.open_in_full_outlined),
                      ),
                    if (row.cells.length < 4)
                      IconButton(
                        key: ValueKey('grid-add-col:${row.id}'),
                        tooltip: 'Add column',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(profile.addGridColumn(row.id), focusElementId: row.id),
                        icon: const Icon(Icons.add_box_outlined),
                      ),
                    IconButton(
                      key: ValueKey('grid-unsplit:${row.id}'),
                      tooltip: 'Unsplit to full-width rows',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _updateActiveProfile(profile.unsplitGridRow(row.id)),
                      icon: const Icon(Icons.view_agenda_outlined),
                    ),
                    // (its columns are always out; this is the sign of its own settings, lit while they are)
                    Icon(Icons.tune_outlined, size: 19, color: rowOpen ? scheme.primary : scheme.onSurfaceVariant),
                    Switch(
                      key: ValueKey('toggle:${row.id}'),
                      value: row.enabled,
                      onChanged: (on) => _updateElement(row.id, (cur) => cur.copyWith(enabled: on)),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),

            // 2. Interactive 2D side-by-side columns + draggable resize splitters
            Padding(
              padding: const EdgeInsets.all(8),
              child: LayoutBuilder(
                builder: (context, box) {
                  final rowWidth = math.max(180.0, box.maxWidth);
                  if (rowWidth < 430) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (ci, cell) in row.cells.indexed) ...[
                          if (ci > 0) const SizedBox(height: 6),
                          _gridCellColumn(context, loaded, profile, row, cell, ci, totalFlex),
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (draggingLeaf && row.cells.length < 4)
                        DragTarget<String>(
                          key: ValueKey('grid-drop-left:${row.id}'),
                          onWillAcceptWithDetails: (d) => d.data != row.id,
                          onAcceptWithDetails: (d) => _updateActiveProfile(
                            profile.placeSideBySide(d.data, row.id, placeBefore: true),
                            focusElementId: d.data,
                          ),
                          builder: (context, cands, _) => Container(
                            width: 28,
                            height: 76,
                            margin: const EdgeInsets.only(right: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cands.isNotEmpty ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cands.isNotEmpty ? scheme.primary : scheme.outlineVariant),
                            ),
                            child: Icon(Icons.add, size: 16, color: scheme.primary),
                          ),
                        ),
                      for (final (ci, cell) in row.cells.indexed) ...[
                        Expanded(
                          flex: cell.flex.clamp(1, 12),
                          child: _gridCellColumn(context, loaded, profile, row, cell, ci, totalFlex),
                        ),
                        if (ci < row.cells.length - 1)
                          _ColumnSplitter(
                            key: ValueKey('grid-splitter:${row.id}:$ci'),
                            leftFlex: cell.flex,
                            rightFlex: row.cells[ci + 1].flex,
                            totalFlex: totalFlex,
                            availableWidth: rowWidth,
                            onResize: (lf, rf) => _updateActiveProfile(
                              profile.resizeGridColumns(row.id, ci, lf, rf),
                              focusElementId: row.id,
                            ),
                          ),
                      ],
                      if (draggingLeaf && row.cells.length < 4)
                        DragTarget<String>(
                          key: ValueKey('grid-drop-right:${row.id}'),
                          onWillAcceptWithDetails: (d) => d.data != row.id,
                          onAcceptWithDetails: (d) => _updateActiveProfile(
                            profile.placeSideBySide(d.data, row.id, placeBefore: false),
                            focusElementId: d.data,
                          ),
                          builder: (context, cands, _) => Container(
                            width: 28,
                            height: 76,
                            margin: const EdgeInsets.only(left: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cands.isNotEmpty ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cands.isNotEmpty ? scheme.primary : scheme.outlineVariant),
                            ),
                            child: Icon(Icons.add, size: 16, color: scheme.primary),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),

            // 3. Grid row style inspector (borders, vertical align, column ratio presets)
            Unfold(
              open: rowOpen,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  Padding(padding: const EdgeInsets.all(12), child: _gridRowInspector(context, profile, row)),
                ],
              ),
            ),

            // 4. Full-width inspector for whichever nested element inside a column is selected
            // (they come out from under the row, and fold back with what was picked last still on them)
            UnfoldLast(
              child: selectedNested == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(height: 1),
                        ColoredBox(
                          color: scheme.surfaceContainerLowest,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_elementIcon(selectedNested), size: 18, color: scheme.primary),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _elementTitle(loaded, profile.docType, selectedNested),
                                            style: theme.textTheme.titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        ActionChip(
                                          key: ValueKey('extract:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.open_in_full_outlined, size: 15),
                                          label: const Text('Full-width row'),
                                          onPressed: () => _updateActiveProfile(
                                            profile.moveToFullWidthRow(
                                              selectedNested!.id,
                                              beforeRowId: parentBoxId ?? row.id,
                                            ),
                                            focusElementId: selectedNested.id,
                                          ),
                                        ),
                                        if (!selectedNested.isField)
                                          ActionChip(
                                            key: ValueKey('delete:${selectedNested.id}'),
                                            visualDensity: VisualDensity.compact,
                                            avatar: const Icon(Icons.delete_outline, size: 15),
                                            label: const Text('Remove'),
                                            onPressed: () => _removeElement(selectedNested!.id),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _elementInspector(context, loaded, profile, selectedNested),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridCellColumn(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    LayoutGridCell cell,
    int colIndex,
    int totalFlex,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pct = ((cell.flex * 100) / totalFlex).round();

    return DragTarget<String>(
      key: ValueKey('grid-cell:${row.id}:${cell.id}'),
      onWillAcceptWithDetails: (d) {
        final item = profile.findElement(d.data);
        return item != null && !item.isGrid && !item.isBox;
      },
      onAcceptWithDetails: (d) {
        final moved = profile.findElement(d.data);
        if (moved != null) _ensureElementScenario(profile, moved);
        _updateActiveProfile(profile.stackInCell(d.data, row.id, cell.id), focusElementId: d.data);
      },
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: hovering
                ? scheme.primaryContainer.withAlpha(140)
                : cell.invert
                ? scheme.inverseSurface.withAlpha(30)
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: hovering ? scheme.primary : scheme.outlineVariant, width: hovering ? 1.8 : 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Column header: width %, invert badge toggle, + add/move, remove column
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Col ${colIndex + 1} · $pct%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('cell-invert:${row.id}:${cell.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 15,
                      tooltip: cell.invert ? 'Normal paper column' : 'White on black badge column',
                      onPressed: () => _updateElement(
                        row.id,
                        (g) => g.copyWith(
                          cells: [for (final c in g.cells) c.id == cell.id ? c.copyWith(invert: !c.invert) : c],
                        ),
                      ),
                      icon: Icon(
                        cell.invert ? Icons.contrast : Icons.invert_colors_outlined,
                        color: cell.invert ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('cell-pick:${row.id}:${cell.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      tooltip: 'Add or move field into this column',
                      onPressed: () => _pickForColumn(loaded, profile, row.id, cell.id),
                      icon: Icon(Icons.add_circle_outline, color: scheme.primary),
                    ),
                  ),
                  if (row.cells.length > 2 || cell.elements.isEmpty)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('cell-remove:${row.id}:${cell.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 15,
                        tooltip: 'Remove column',
                        onPressed: () => _updateActiveProfile(profile.removeGridColumn(row.id, cell.id)),
                        icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              if (cell.elements.isEmpty)
                InkWell(
                  onTap: () => _pickForColumn(loaded, profile, row.id, cell.id),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                    alignment: Alignment.center,
                    child: Text(
                      hovering ? 'Drop here' : 'Drop field or tap +',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (final (si, sub) in cell.elements.indexed)
                  _cellElementTile(context, loaded, profile, row, cell, sub, si),
            ],
          ),
        );
      },
    );
  }

  Widget _cellElementTile(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement row,
    LayoutGridCell cell,
    LayoutElement sub,
    int subIdx,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = _expandedElementId == sub.id;
    final focused = _lastFocusedElementId == sub.id;

    return _wrapInsertedAnchor(
      sub.id,
      Padding(
        key: ValueKey('element:${sub.id}'),
        padding: const EdgeInsets.only(top: 4),
        child: Material(
          color: selected ? scheme.secondaryContainer : scheme.surface,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() {
              final opening = !selected;
              _lastFocusedElementId = sub.id;
              _expandedElementId = opening ? sub.id : null;
              if (opening) _ensureElementScenario(profile, sub);
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: selected
                      ? scheme.primary
                      : focused
                      ? scheme.primary.withAlpha(150)
                      : scheme.outlineVariant.withAlpha(140),
                ),
              ),
              child: Row(
                children: [
                  _dragHandle(context, loaded, profile.docType, sub, compact: true),
                  Expanded(
                    child: LongPressDraggable<String>(
                      data: sub.id,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      onDragStarted: () => setState(() {
                        _draggingElementId = sub.id;
                        _lastFocusedElementId = sub.id;
                      }),
                      onDragEnd: (_) => setState(() => _draggingElementId = null),
                      onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
                      feedback: _dragFeedback(context, loaded, profile.docType, sub),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _elementTitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: sub.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            _elementSubtitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (cell.elements.length > 1 && subIdx > 0)
                    SizedBox(
                      width: 20,
                      height: 22,
                      child: IconButton(
                        key: ValueKey('cell-up:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 15,
                        tooltip: 'Move up in column',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInCell(row.id, cell.id, subIdx, subIdx - 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                    ),
                  SizedBox(
                    width: 26,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('toggle:${sub.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 17,
                      tooltip: sub.enabled ? 'Hide field' : 'Show field',
                      onPressed: () {
                        final nextOn = !sub.enabled;
                        if (nextOn) _ensureElementScenario(profile, sub);
                        _updateElement(sub.id, (c) => c.copyWith(enabled: nextOn));
                      },
                      icon: Icon(
                        sub.enabled ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        color: sub.enabled ? scheme.primary : scheme.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridRowInspector(BuildContext context, LayoutProfile profile, LayoutElement row) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Column widths (or drag the vertical bar between columns)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (row.cells.length == 2) ...[
              for (final (key, label, flexes) in const [
                ('3-9', '25% / 75%', [3, 9]),
                ('4-8', '33% / 67%', [4, 8]),
                ('6-6', '50% / 50%', [6, 6]),
                ('8-4', '67% / 33%', [8, 4]),
                ('9-3', '75% / 25%', [9, 3]),
              ])
                ChoiceChip(
                  key: ValueKey('grid-ratio:${row.id}:$key'),
                  label: Text(label),
                  selected: row.cells[0].flex == flexes[0] && row.cells[1].flex == flexes[1],
                  onSelected: (_) =>
                      _updateActiveProfile(profile.applyGridFlexPreset(row.id, flexes), focusElementId: row.id),
                ),
            ] else
              ActionChip(
                key: ValueKey('grid-ratio:${row.id}:equal'),
                label: const Text('Equal column widths'),
                onPressed: () =>
                    _updateActiveProfile(profile.applyGridFlexPreset(row.id, const []), focusElementId: row.id),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Grid border', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in gridBorderLabels.entries)
              ChoiceChip(
                key: ValueKey('grid-border:${row.id}:$key'),
                label: Text(value),
                selected: row.border == key,
                onSelected: (_) => _updateElement(row.id, (g) => g.copyWith(border: key)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Vertical alignment & empty columns', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in gridValignLabels.entries)
              ChoiceChip(
                key: ValueKey('grid-valign:${row.id}:$key'),
                label: Text(value),
                selected: row.valign == key,
                onSelected: (_) => _updateElement(row.id, (g) => g.copyWith(valign: key)),
              ),
            FilterChip(
              key: ValueKey('grid-collapse:${row.id}'),
              label: const Text('Auto-collapse empty columns'),
              selected: row.collapseEmpty,
              onSelected: (on) => _updateElement(row.id, (g) => g.copyWith(collapseEmpty: on)),
            ),
          ],
        ),
      ],
    );
  }

  int _boxPrintablePct(LayoutProfile profile, LayoutElement boxEl) {
    final dots = profile.paperWidth == '58mm' ? 384 : 576;
    final bw = switch (boxEl.style) {
      'none' => 0,
      'double' => 6,
      'stars' => 10,
      _ => 2,
    };
    final invRim = (boxEl.invert && boxEl.style != 'none') ? 3 : 0;
    final minInner = math.min(64, math.max(24, dots - 2 * (bw + invRim) - 8));
    final effMargin = math.min(boxEl.margin.clamp(0, 96), math.max(0, (dots - minInner - 2 * (bw + invRim)) ~/ 2));
    final boxW = math.max(24, dots - 2 * effMargin);
    final reqPad = math.max(boxEl.invert ? 4 : 0, boxEl.padding.clamp(0, 36));
    final effPad = math.min(reqPad, math.max(0, (boxW - minInner - 2 * (bw + invRim)) ~/ 2));
    final inner = math.max(24, boxW - 2 * (bw + invRim + effPad));
    return ((inner * 100) / dots).round().clamp(10, 100);
  }

  Widget _boxCard(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement boxEl,
    int index,
    int total,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final boxOpen = _expandedElementId == boxEl.id;
    final boxFocused = _lastFocusedElementId == boxEl.id;
    final pct = _boxPrintablePct(profile, boxEl);
    final showInlineUnbox = boxEl.elements.isNotEmpty && MediaQuery.sizeOf(context).width >= 430;

    LayoutElement? selectedNested;
    for (final sub in boxEl.elements) {
      if (!sub.isGrid && sub.id == _expandedElementId) {
        selectedNested = sub;
        break;
      }
    }

    final visualInset = (boxEl.margin * 0.22).clamp(0.0, 24.0);
    final styleLabel = boxStyleLabels[boxEl.style] ?? boxEl.style;
    final countSuffix = boxEl.elements.isEmpty ? '' : ' (${boxEl.elements.length})';

    return _wrapInsertedAnchor(
      boxEl.id,
      Card(
        key: ValueKey('element:${boxEl.id}'),
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_rowRadius),
          side: BorderSide(color: scheme.tertiary.withAlpha(boxFocused ? 185 : 110), width: boxFocused ? 1.6 : 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Bounding box header bar
            InkWell(
              onTap: () => setState(() {
                _lastFocusedElementId = boxEl.id;
                _expandedElementId = boxOpen ? null : boxEl.id;
              }),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(_rowRadius)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                child: Row(
                  children: [
                    _dragHandle(context, loaded, profile.docType, boxEl),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('up:${boxEl.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move box up',
                            onPressed: index > 0 ? () => _moveElement(index, index - 1) : null,
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                        ),
                        SizedBox(
                          width: 24,
                          height: 20,
                          child: IconButton(
                            key: ValueKey('down:${boxEl.id}'),
                            padding: EdgeInsets.zero,
                            iconSize: 16,
                            tooltip: 'Move box down',
                            onPressed: index < total - 1 ? () => _moveElement(index, index + 1) : null,
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.crop_din_outlined, size: 19, color: boxEl.enabled ? scheme.tertiary : scheme.outline),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bounding box · $styleLabel$countSuffix',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: boxEl.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            boxEl.enabled
                                ? 'Margin ${boxEl.margin} dots · $pct% printable width${boxEl.invert ? ' · Inverted' : ''}'
                                : 'Hidden',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('box-pick:${boxEl.id}'),
                      tooltip: 'Add or move element into box',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _pickForBox(loaded, profile, boxEl.id),
                      icon: Icon(Icons.add_circle_outline, color: scheme.tertiary),
                    ),
                    if (showInlineUnbox)
                      IconButton(
                        key: ValueKey('box-unbox:${boxEl.id}'),
                        tooltip: 'Unbox (keep elements as normal rows)',
                        iconSize: 19,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _updateActiveProfile(profile.unboxElement(boxEl.id)),
                        icon: const Icon(Icons.view_agenda_outlined),
                      ),
                    IconButton(
                      key: ValueKey('delete:${boxEl.id}'),
                      tooltip: 'Remove bounding box',
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeElement(boxEl.id),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    Icon(Icons.tune_outlined, size: 19, color: boxOpen ? scheme.primary : scheme.onSurfaceVariant),
                    Switch(
                      key: ValueKey('toggle:${boxEl.id}'),
                      value: boxEl.enabled,
                      onChanged: (on) => _updateElement(boxEl.id, (cur) => cur.copyWith(enabled: on)),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),

            // 2. Box interior DragTarget (visually inset by outer margin)
            Padding(
              padding: EdgeInsets.fromLTRB(8 + visualInset, 8, 8 + visualInset, 8),
              child: DragTarget<String>(
                key: ValueKey('box-drop:${boxEl.id}'),
                onWillAcceptWithDetails: (d) {
                  if (d.data == boxEl.id) return false;
                  final cand = profile.findElement(d.data);
                  return cand != null && !cand.isBox;
                },
                onAcceptWithDetails: (d) {
                  final moved = profile.findElement(d.data);
                  if (moved != null) _ensureElementScenario(profile, moved);
                  _updateActiveProfile(profile.putInBox(d.data, boxEl.id), focusElementId: d.data);
                },
                builder: (context, candidates, _) {
                  final hovering = candidates.isNotEmpty;
                  final borderCol = hovering
                      ? scheme.tertiary
                      : boxEl.style == 'none'
                      ? scheme.outlineVariant.withAlpha(110)
                      : scheme.tertiary.withAlpha(150);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: hovering
                          ? scheme.tertiaryContainer.withAlpha(120)
                          : boxEl.invert
                          ? scheme.inverseSurface.withAlpha(28)
                          : scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: borderCol,
                        width: hovering ? 2.0 : (boxEl.style == 'double' ? 2.2 : 1.2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (boxEl.elements.isEmpty)
                          InkWell(
                            onTap: () => _pickForBox(loaded, profile, boxEl.id),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                              child: Text(
                                hovering
                                    ? 'Drop here to place inside bounding box'
                                    : 'Drop fields or 2D rows here, or tap + to group inside this box',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          )
                        else
                          for (final (si, sub) in boxEl.elements.indexed)
                            if (sub.isGrid)
                              _gridRowCard(
                                context,
                                loaded,
                                profile,
                                sub,
                                si,
                                boxEl.elements.length,
                                parentBoxId: boxEl.id,
                              )
                            else
                              _boxElementTile(context, loaded, profile, boxEl, sub, si),
                      ],
                    ),
                  );
                },
              ),
            ),

            // 3. Bounding box outline & margin inspector
            Unfold(
              open: boxOpen,
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  Padding(padding: const EdgeInsets.all(12), child: _boxInspector(context, profile, boxEl)),
                ],
              ),
            ),

            // 4. Full-width inspector for whichever nested leaf element inside the box is selected
            // (they come out from under the row, and fold back with what was picked last still on them)
            UnfoldLast(
              child: selectedNested == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(height: 1),
                        ColoredBox(
                          color: scheme.surfaceContainerLowest,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_elementIcon(selectedNested), size: 18, color: scheme.primary),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _elementTitle(loaded, profile.docType, selectedNested),
                                            style: theme.textTheme.titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        ActionChip(
                                          key: ValueKey('insert-below:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.playlist_add_outlined, size: 15),
                                          label: const Text('Add element below'),
                                          onPressed: () => _addElement(afterElementId: selectedNested!.id),
                                        ),
                                        ActionChip(
                                          key: ValueKey('extract:${selectedNested.id}'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.open_in_full_outlined, size: 15),
                                          label: const Text('Move out of box'),
                                          onPressed: () => _updateActiveProfile(
                                            profile.moveToFullWidthRow(selectedNested!.id, beforeRowId: boxEl.id),
                                            focusElementId: selectedNested.id,
                                          ),
                                        ),
                                        if (!selectedNested.isField)
                                          ActionChip(
                                            key: ValueKey('delete:${selectedNested.id}'),
                                            visualDensity: VisualDensity.compact,
                                            avatar: const Icon(Icons.delete_outline, size: 15),
                                            label: const Text('Remove'),
                                            onPressed: () => _removeElement(selectedNested!.id),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _elementInspector(context, loaded, profile, selectedNested),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _boxElementTile(
    BuildContext context,
    PrintLayoutsSettings loaded,
    LayoutProfile profile,
    LayoutElement boxEl,
    LayoutElement sub,
    int subIdx,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = _expandedElementId == sub.id;
    final focused = _lastFocusedElementId == sub.id;

    return _wrapInsertedAnchor(
      sub.id,
      Padding(
        key: ValueKey('element:${sub.id}'),
        padding: EdgeInsets.only(top: subIdx == 0 ? 0 : 4),
        child: Material(
          color: selected ? scheme.secondaryContainer : scheme.surface,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() {
              final opening = !selected;
              _lastFocusedElementId = sub.id;
              _expandedElementId = opening ? sub.id : null;
              if (opening) _ensureElementScenario(profile, sub);
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: selected
                      ? scheme.primary
                      : focused
                      ? scheme.primary.withAlpha(150)
                      : scheme.outlineVariant.withAlpha(140),
                ),
              ),
              child: Row(
                children: [
                  _dragHandle(context, loaded, profile.docType, sub, compact: true),
                  Icon(_elementIcon(sub), size: 17, color: sub.enabled ? scheme.primary : scheme.outline),
                  const SizedBox(width: 6),
                  Expanded(
                    child: LongPressDraggable<String>(
                      data: sub.id,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      onDragStarted: () => setState(() {
                        _draggingElementId = sub.id;
                        _lastFocusedElementId = sub.id;
                      }),
                      onDragEnd: (_) => setState(() => _draggingElementId = null),
                      onDraggableCanceled: (_, _) => setState(() => _draggingElementId = null),
                      feedback: _dragFeedback(context, loaded, profile.docType, sub),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _elementTitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: sub.enabled ? null : scheme.outline,
                            ),
                          ),
                          Text(
                            _elementSubtitle(loaded, profile.docType, sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (boxEl.elements.length > 1 && subIdx > 0)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('box-up:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        tooltip: 'Move up in box',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInBox(boxEl.id, subIdx, subIdx - 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                    ),
                  if (boxEl.elements.length > 1 && subIdx < boxEl.elements.length - 1)
                    SizedBox(
                      width: 22,
                      height: 24,
                      child: IconButton(
                        key: ValueKey('box-down:${sub.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        tooltip: 'Move down in box',
                        onPressed: () => _updateActiveProfile(
                          profile.moveInBox(boxEl.id, subIdx, subIdx + 1),
                          focusElementId: sub.id,
                        ),
                        icon: const Icon(Icons.keyboard_arrow_down),
                      ),
                    ),
                  SizedBox(
                    width: 26,
                    height: 24,
                    child: IconButton(
                      key: ValueKey('toggle:${sub.id}'),
                      padding: EdgeInsets.zero,
                      iconSize: 17,
                      tooltip: sub.enabled ? 'Hide element' : 'Show element',
                      onPressed: () {
                        final nextOn = !sub.enabled;
                        if (nextOn) _ensureElementScenario(profile, sub);
                        _updateElement(sub.id, (c) => c.copyWith(enabled: nextOn));
                      },
                      icon: Icon(
                        sub.enabled ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        color: sub.enabled ? scheme.primary : scheme.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _boxInspector(BuildContext context, LayoutProfile profile, LayoutElement boxEl) {
    final theme = Theme.of(context);
    final pct = _boxPrintablePct(profile, boxEl);
    final showUnboxChip = boxEl.elements.isNotEmpty && MediaQuery.sizeOf(context).width < 430;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showUnboxChip) ...[
          ActionChip(
            key: ValueKey('box-unbox:${boxEl.id}'),
            avatar: const Icon(Icons.view_agenda_outlined, size: 16),
            label: const Text('Unbox (keep elements)'),
            onPressed: () => _updateActiveProfile(profile.unboxElement(boxEl.id)),
          ),
          const SizedBox(height: 10),
        ],
        Text('Outline style', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in boxStyleLabels.entries)
              ChoiceChip(
                key: ValueKey('box-style:${boxEl.id}:$key'),
                label: Text(value),
                selected: boxEl.style == key,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(style: key)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Outer margin: ${boxEl.margin} dots per side ($pct% printable width inside)',
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (m, label) in const [
              (0, 'Flush (0)'),
              (12, 'Small (12)'),
              (24, 'Medium (24)'),
              (48, 'Wide (48)'),
              (72, 'Inset (72)'),
            ])
              ChoiceChip(
                key: ValueKey('box-margin:${boxEl.id}:$m'),
                label: Text(label),
                selected: boxEl.margin == m,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(margin: m)),
              ),
          ],
        ),
        Slider(
          key: ValueKey('box-margin-slider:${boxEl.id}'),
          min: 0,
          max: 96,
          divisions: 24,
          label: '${boxEl.margin} dots',
          value: boxEl.margin.clamp(0, 96).toDouble(),
          onChanged: (v) => _updateElement(boxEl.id, (b) => b.copyWith(margin: v.round())),
        ),
        Text('Inner padding (clearance inside outline)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (p, label) in const [
              (0, 'Tight (0)'),
              (6, 'Compact (6)'),
              (12, 'Normal (12)'),
              (20, 'Roomy (20)'),
              (32, 'Wide (32)'),
            ])
              ChoiceChip(
                key: ValueKey('box-padding:${boxEl.id}:$p'),
                label: Text(label),
                selected: boxEl.padding == p,
                onSelected: (_) => _updateElement(boxEl.id, (b) => b.copyWith(padding: p)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilterChip(
              key: ValueKey('box-invert:${boxEl.id}'),
              label: const Text('White on black'),
              selected: boxEl.invert,
              onSelected: (on) => _updateElement(boxEl.id, (b) => b.copyWith(invert: on)),
            ),
            FilterChip(
              key: ValueKey('box-collapse:${boxEl.id}'),
              label: const Text('Auto-hide when empty'),
              selected: boxEl.collapseEmpty,
              onSelected: (on) => _updateElement(boxEl.id, (b) => b.copyWith(collapseEmpty: on)),
            ),
          ],
        ),
      ],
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
        if (el.isField && profile.docType == 'bill' && el.field.startsWith('restaurant_'))
          ..._restaurantNote(context, el),
        if (!isGraphic && loaded.catalog.hasTextScale)
          TextSizePicker(
            id: el.id,
            size: el.size,
            places: loaded.catalog.textPlaces,
            tall: loaded.catalog.textStretches.contains('tall'),
            wide: loaded.catalog.textStretches.contains('wide'),
            onChanged: (word) => _updateElement(el.id, (c) => c.copyWith(size: word)),
          )
        else ...[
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
        ],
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
              if (el.options.containsKey('show_label'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:show_label'),
                  label: Text(el.field == 'restaurant_fax' ? 'Show "Fax" prefix' : 'Show "Phone" prefix'),
                  selected: el.options['show_label'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'show_label': on})),
                ),
              if (el.options.containsKey('all_orders'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:all_orders'),
                  label: const Text('Show on non-delivery bills too'),
                  selected: el.options['all_orders'] == true,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'all_orders': on})),
                ),
              if (el.options.containsKey('top_divider'))
                FilterChip(
                  key: ValueKey('opt:${el.id}:top_divider'),
                  label: const Text('Show top divider'),
                  selected: el.options['top_divider'] != false,
                  onSelected: (on) =>
                      _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'top_divider': on})),
                ),
            ],
          ),
          if (el.options.containsKey('mod_size') && loaded.catalog.hasTextScale) ...[
            const SizedBox(height: 8),
            TextSizePicker(
              id: el.id,
              what: 'mod-size',
              title: 'Choices & notes size',
              size: el.options['mod_size'] as String? ?? 'normal',
              places: loaded.catalog.textPlaces,
              tall: loaded.catalog.textStretches.contains('tall'),
              wide: loaded.catalog.textStretches.contains('wide'),
              onChanged: (word) => _updateElement(el.id, (c) => c.copyWith(options: {...c.options, 'mod_size': word})),
            ),
          ] else if (el.options.containsKey('mod_size')) ...[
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
      color: theme.scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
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
          Expanded(
            // The paper lies in a tray of its own, darker than the screen, so that the paper is the brightest
            // thing on the screen by day and in the dark. The tray takes the rest of the pane from edge to
            // edge: the paper has the room across it had before there was a tray (phones first).
            child: Container(
              key: const ValueKey('layout-paper-stage'),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                child: Center(
                  // It comes out of the printer's slot once as the preview opens, and again when another
                  // paper is asked for (another kind, layout, width or sample order). An edit to the layout
                  // is the same paper: it changes where it lies.
                  child: PaperFeed(
                    feed: (
                      profile.docType,
                      profile.id,
                      profile.paperWidth,
                      _scenario,
                      picked?.orderId,
                      _selectedTicketStation,
                    ),
                    child: PaperView(key: const ValueKey('layout-live-paper'), pages: pages, width: 340),
                  ),
                ),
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

enum _HoverZone { above, below, leftColumn, rightColumn }

/// Wraps a canvas row in a 2D [DragTarget]: dragging along the left handle gutter or top/bottom edges
/// reorders rows vertically, while dragging onto the left or right half of a row splits it into side-by-side
/// 2D columns.
class _CanvasRowDropTarget extends StatefulWidget {
  const _CanvasRowDropTarget({
    super.key,
    required this.rowId,
    required this.isGridRow,
    required this.canSplitSideBySide,
    required this.canDragItemSplit,
    required this.onDropAbove,
    required this.onDropBelow,
    required this.onDropLeftColumn,
    required this.onDropRightColumn,
    required this.child,
  });

  final String rowId;
  final bool isGridRow;
  final bool canSplitSideBySide;
  final bool Function(String draggedId) canDragItemSplit;
  final ValueChanged<String> onDropAbove;
  final ValueChanged<String> onDropBelow;
  final ValueChanged<String> onDropLeftColumn;
  final ValueChanged<String> onDropRightColumn;
  final Widget child;

  @override
  State<_CanvasRowDropTarget> createState() => _CanvasRowDropTargetState();
}

class _CanvasRowDropTargetState extends State<_CanvasRowDropTarget> {
  _HoverZone? _zone;

  _HoverZone _resolveZone(Offset globalOffset, String draggedId) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _HoverZone.above;
    final local = box.globalToLocal(globalOffset);
    final w = box.size.width;
    final h = box.size.height;
    final canSplit = widget.canSplitSideBySide && !widget.isGridRow && widget.canDragItemSplit(draggedId);
    if (!canSplit || local.dx < 72 || local.dy < h * 0.22 || local.dy > h * 0.78) {
      return local.dy < h * 0.5 ? _HoverZone.above : _HoverZone.below;
    }
    final midX = 72 + (w - 72) * 0.5;
    return local.dx < midX ? _HoverZone.leftColumn : _HoverZone.rightColumn;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != widget.rowId,
      onMove: (d) {
        final next = _resolveZone(d.offset, d.data);
        if (_zone != next) setState(() => _zone = next);
      },
      onLeave: (_) {
        if (_zone != null) setState(() => _zone = null);
      },
      onAcceptWithDetails: (d) {
        final target = _resolveZone(d.offset, d.data);
        setState(() => _zone = null);
        switch (target) {
          case _HoverZone.above:
            widget.onDropAbove(d.data);
          case _HoverZone.below:
            widget.onDropBelow(d.data);
          case _HoverZone.leftColumn:
            widget.onDropLeftColumn(d.data);
          case _HoverZone.rightColumn:
            widget.onDropRightColumn(d.data);
        }
      },
      builder: (context, candidates, _) {
        final active = candidates.isNotEmpty ? _zone : null;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            widget.child,
            if (active == _HoverZone.above)
              Positioned(
                top: -2,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            if (active == _HoverZone.below)
              Positioned(
                bottom: 2,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            if (active == _HoverZone.leftColumn || active == _HoverZone.rightColumn)
              Positioned.fill(
                bottom: 6,
                child: IgnorePointer(
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: active == _HoverZone.leftColumn
                                ? scheme.primaryContainer.withAlpha(190)
                                : Colors.transparent,
                            borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                            border: active == _HoverZone.leftColumn
                                ? Border.all(color: scheme.primary, width: 2)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: active == _HoverZone.leftColumn
                              ? Text(
                                  'Left column',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: active == _HoverZone.rightColumn
                                ? scheme.primaryContainer.withAlpha(190)
                                : Colors.transparent,
                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(12)),
                            border: active == _HoverZone.rightColumn
                                ? Border.all(color: scheme.primary, width: 2)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: active == _HoverZone.rightColumn
                              ? Text(
                                  'Right column',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Draggable vertical bar between two adjacent columns of a 2D `grid_row` that adjusts their `flex` weights.
class _ColumnSplitter extends StatefulWidget {
  const _ColumnSplitter({
    super.key,
    required this.leftFlex,
    required this.rightFlex,
    required this.totalFlex,
    required this.availableWidth,
    required this.onResize,
  });

  final int leftFlex;
  final int rightFlex;
  final int totalFlex;
  final double availableWidth;
  final void Function(int leftFlex, int rightFlex) onResize;

  @override
  State<_ColumnSplitter> createState() => _ColumnSplitterState();
}

class _ColumnSplitterState extends State<_ColumnSplitter> {
  int _startLeft = 6;
  int _pairSum = 12;
  double _accumDx = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        setState(() {
          _dragging = true;
          _startLeft = widget.leftFlex;
          _pairSum = (widget.leftFlex + widget.rightFlex).clamp(2, 24);
          _accumDx = 0;
        });
      },
      onHorizontalDragUpdate: (details) {
        _accumDx += details.delta.dx;
        final pxPerFlex = math.max(12.0, widget.availableWidth / math.max(1, widget.totalFlex));
        final delta = (_accumDx / pxPerFlex).round();
        final minF = _pairSum >= 4 ? 2 : 1;
        final nextLeft = (_startLeft + delta).clamp(minF, _pairSum - minF);
        final nextRight = _pairSum - nextLeft;
        if (nextLeft != widget.leftFlex || nextRight != widget.rightFlex) {
          widget.onResize(nextLeft, nextRight);
        }
      },
      onHorizontalDragEnd: (_) => setState(() => _dragging = false),
      onHorizontalDragCancel: () => setState(() => _dragging = false),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: Tooltip(
          message: 'Drag left or right to resize column widths',
          child: SizedBox(
            width: 14,
            height: 76,
            child: Center(
              child: Container(
                width: 4,
                height: 36,
                decoration: BoxDecoration(
                  color: _dragging ? scheme.primary : scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
