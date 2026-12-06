part of '../print_layouts_screen.dart';

/// The paper beside the editor: drawn by the screen itself at once, and as the hub lays it out a moment
/// after the last change; the kind of order the sample is of (moved to one that prints the field being
/// worked on), a real ticket picked to stand in for the sample, and the pane that shows the paper under
/// its slot.
mixin _PrintLayoutsPreview on _PrintLayoutsCore {
  Timer? _previewDebounce;
  String _hubPreviewKey = '';
  final Map<String, PaperStep> _barcodeCache = {};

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
