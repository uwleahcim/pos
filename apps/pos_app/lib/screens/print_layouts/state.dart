part of '../print_layouts_screen.dart';

/// What the print layout editor holds that more than one of its parts reads: what the hub answered, the
/// profiles and the logos as they are being edited, the restaurant a sample speaks of, which paper and
/// which profile is up, which row is open, was last worked on, was just put in or is being dragged, what
/// the sample is of, and the pages the hub last laid out. What one part keeps is in that part's file.
abstract class _PrintLayoutsCore extends State<PrintLayoutsScreen> {
  PrintLayoutsSettings? _loaded;
  String? _loadError;
  List<LayoutProfile> _profiles = [];
  List<LayoutLogo> _logos = [];

  /// What a sample says of the restaurant: as the hub read it out, or as it was just saved from here.
  RestaurantDetails? _restaurant;

  String _selectedDocType = 'ticket'; // ticket | bill | pack | labels
  String? _selectedProfileId;
  bool _rulesExpanded = false;
  String? _expandedElementId;
  String? _lastFocusedElementId;
  String? _justInsertedElementId;
  String? _draggingElementId;
  String? _scenario;
  ExistingTicketSummary? _selectedTicket;
  String? _selectedTicketStation;

  bool _saving = false;
  bool _sampling = false;
  List<SaveProblem> _problems = const [];

  List<List<PaperStep>>? _hubPreviewPages;

  LayoutProfile? _defaultProfileOf(String docType) =>
      _profiles.where((p) => p.docType == docType && p.isDefault).firstOrNull ??
      _profiles.where((p) => p.docType == docType).firstOrNull;

  LayoutProfile? get _activeProfile {
    if (_profiles.isEmpty) return null;
    return _profiles.where((p) => p.id == _selectedProfileId).firstOrNull ??
        _defaultProfileOf(_selectedDocType) ??
        _profiles.first;
  }
}

/// How round a row of the editor is, whichever kind it is and whether or not it is the one worked on.
const _rowRadius = 16.0;

/// The fields that print in two columns across the paper: there is no alignment to choose for them.
const _twoColumnFields = {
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
