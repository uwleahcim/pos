import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../print_layouts.dart';
import '../print_log.dart';
import 'compact.dart';
import 'expressive.dart';
import 'from_the_top.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'paper_view.dart';
import 'words_room.dart';

/// Dialog for creating a new paper profile, optionally starting from an existing profile's layout.
class NewLayoutProfileDialog extends StatefulWidget {
  const NewLayoutProfileDialog({
    super.key,
    required this.existing,
    required this.defaults,
    this.initialDocType = 'ticket',
  });

  final List<LayoutProfile> existing;
  final List<LayoutProfile> defaults;
  final String initialDocType;

  @override
  State<NewLayoutProfileDialog> createState() => _NewLayoutProfileDialogState();
}

class _NewLayoutProfileDialogState extends State<NewLayoutProfileDialog> {
  final _name = TextEditingController();
  late String _docType = docTypeSingular.containsKey(widget.initialDocType) ? widget.initialDocType : 'ticket';
  String? _cloneFromId;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<LayoutProfile> get _sameType => [
    for (final p in widget.existing)
      if (p.docType == _docType) p,
  ];

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for the profile.');
      return;
    }
    final taken = {for (final p in widget.existing) p.id};
    var base = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = '$_docType-custom';
    var id = base;
    var n = 2;
    while (taken.contains(id)) {
      id = '$base-$n';
      n++;
    }
    final template =
        widget.existing.where((p) => p.id == _cloneFromId && p.docType == _docType).firstOrNull ??
        widget.defaults.where((p) => p.docType == _docType && p.isDefault).firstOrNull ??
        widget.existing.where((p) => p.docType == _docType).firstOrNull;

    final created = LayoutProfile(
      id: id,
      name: name,
      docType: _docType,
      enabled: true,
      isDefault: false,
      paperWidth: template?.paperWidth ?? '80mm',
      match: const ProfileMatch(),
      elements: [for (final el in template?.elements ?? const <LayoutElement>[]) el.copyWith()],
    );
    Navigator.of(context).pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final clones = _sameType;
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: const Text('New paper profile'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Creates an override layout for specific orders, stations or check states (falls back to the default layout when not matched).',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('new-profile-doctype'),
                initialValue: _docType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Paper type', border: OutlineInputBorder(), isDense: true),
                items: [
                  for (final MapEntry(:key, :value) in docTypeSingular.entries)
                    DropdownMenuItem(
                      value: key,
                      child: Text(value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (next) {
                  if (next == null) return;
                  setState(() {
                    _docType = next;
                    _cloneFromId = null;
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('new-profile-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Profile name',
                  hintText: switch (_docType) {
                    'bill' => 'Patio receipt, Curbside bill…',
                    'pack' => 'Large catering checklist…',
                    'labels' => 'Driver QR bag slip…',
                    _ => 'Sushi ticket, Rush ticket…',
                  },
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _create(),
              ),
              if (clones.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  key: const ValueKey('new-profile-clone'),
                  initialValue: _cloneFromId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Start from layout',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Standard fields', overflow: TextOverflow.ellipsis),
                    ),
                    for (final p in clones)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (val) => setState(() => _cloneFromId = val),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: TextStyle(color: scheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('new-profile-save'), onPressed: _create, child: const Text('Create')),
      ],
    );
  }
}

/// Sheet for picking a custom element (`grid_row`, `box`, `barcode_2d`, `logo`, `custom_text`, `tip_guide`,
/// `divider`, `spacer`) to add to the active profile.
class AddLayoutElementDialog extends StatelessWidget {
  const AddLayoutElementDialog({
    super.key,
    required this.docType,
    this.allowGridRow = true,
    this.allowBox = true,
    this.insertionHint,
  });

  final String docType;
  final bool allowGridRow;
  final bool allowBox;
  final String? insertionHint;

  static const _layoutKinds = {'grid_row', 'box', 'divider', 'spacer'};

  static const _items = <(String, IconData, String, String)>[
    (
      'grid_row',
      Icons.view_column_outlined,
      '2D side-by-side grid row',
      'Place 2 to 4 fields, QR codes or logos side by side with resizable columns',
    ),
    (
      'box',
      Icons.crop_din_outlined,
      'Bounding box',
      'Group fields or rows inside a solid, dashed, double or starred outline with margin',
    ),
    (
      'divider',
      Icons.horizontal_rule_outlined,
      'Divider line',
      'Dashed, double, solid or starred separator across the paper',
    ),
    ('spacer', Icons.expand_outlined, 'Blank space', '1 to 6 lines of blank paper feed between sections'),
    (
      'custom_text',
      Icons.notes_outlined,
      'Custom text',
      'Notes, Wi-Fi password, policies or banners with {table}, {server} and more',
    ),
    (
      'logo',
      Icons.image_outlined,
      'Logo or emblem',
      'Upload a monochrome logo image or generate a crisp restaurant crest',
    ),
    (
      'tip_guide',
      Icons.percent_outlined,
      'Suggested tips & signature',
      'Calculated tip percentages (18%, 20%, 25%), tip/total lines and signature line',
    ),
    (
      'barcode_2d',
      Icons.qr_code_2_outlined,
      '2D barcode / QR code',
      'QR code, PDF417 or Data Matrix: delivery address, payment link or order #',
    ),
    (
      'barcode_delivery',
      Icons.pin_drop_outlined,
      'Delivery address QR code',
      'Driver scans to open the customer’s delivery address in Maps',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), side = boxSide(context);
    final scheme = theme.colorScheme;
    final allowed = [
      for (final item in _items)
        if ((allowGridRow || item.$1 != 'grid_row') && (allowBox || item.$1 != 'box')) item,
    ];
    final layoutItems = [
      for (final item in allowed)
        if (_layoutKinds.contains(item.$1)) item,
    ];
    final contentItems = [
      for (final item in allowed)
        if (!_layoutKinds.contains(item.$1)) item,
    ];

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Add to paper'),
          if (insertionHint != null && insertionHint!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                insertionHint!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 12), // a row lights up from edge to edge
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (layoutItems.isNotEmpty) ...[
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 2, side, 2),
                  child: Text('Layout & grouping', style: theme.textTheme.labelLarge),
                ),
                for (final (kind, icon, title, subtitle) in layoutItems)
                  ListTile(
                    key: ValueKey('add-kind:$kind'),
                    contentPadding: EdgeInsets.symmetric(horizontal: side),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(icon),
                    title: Text(title),
                    subtitle: Text(subtitle),
                    onTap: () => Navigator.of(context).pop(kind),
                  ),
              ],
              if (contentItems.isNotEmpty) ...[
                if (layoutItems.isNotEmpty) const Divider(height: 10),
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 2, side, 2),
                  child: Text('Content, codes & branding', style: theme.textTheme.labelLarge),
                ),
                for (final (kind, icon, title, subtitle) in contentItems)
                  ListTile(
                    key: ValueKey('add-kind:$kind'),
                    contentPadding: EdgeInsets.symmetric(horizontal: side),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(icon),
                    title: Text(title),
                    subtitle: Text(subtitle),
                    onTap: () => Navigator.of(context).pop(kind),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

/// Dialog for moving an existing element or creating a new custom element directly inside a column of a 2D
/// `grid_row` or inside a `box` bounding box. Returns `'move:<elementId>'` or `'new:<kind>'`.
class PickColumnElementDialog extends StatelessWidget {
  const PickColumnElementDialog({
    super.key,
    required this.movableElements,
    required this.titleOf,
    this.dialogTitle = 'Place in column',
    this.newSectionLabel = 'New element in this column',
    this.moveSectionLabel = 'Move an existing field into this column',
    this.allowGridRow = false,
  });

  final List<LayoutElement> movableElements;
  final String Function(LayoutElement el) titleOf;
  final String dialogTitle;
  final String newSectionLabel;
  final String moveSectionLabel;
  final bool allowGridRow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), side = boxSide(context);
    return AlertDialog(
      title: Text(dialogTitle),
      contentPadding: const EdgeInsets.symmetric(vertical: 12), // a row lights up from edge to edge
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(side, 4, side, 4),
                child: Text(newSectionLabel, style: theme.textTheme.labelLarge),
              ),
              for (final (kind, icon, title, _) in AddLayoutElementDialog._items)
                if (kind != 'box' && (allowGridRow || kind != 'grid_row'))
                  ListTile(
                    key: ValueKey('col-new:$kind'),
                    contentPadding: EdgeInsets.symmetric(horizontal: side),
                    dense: true,
                    leading: Icon(icon, size: 20),
                    title: Text(title),
                    onTap: () => Navigator.of(context).pop('new:$kind'),
                  ),
              if (movableElements.isNotEmpty) ...[
                const Divider(height: 12),
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 4, side, 4),
                  child: Text(moveSectionLabel, style: theme.textTheme.labelLarge),
                ),
                for (final el in movableElements)
                  ListTile(
                    key: ValueKey('col-move:${el.id}'),
                    contentPadding: EdgeInsets.symmetric(horizontal: side),
                    dense: true,
                    leading: const Icon(Icons.drive_file_move_outline, size: 20),
                    title: Text(titleOf(el)),
                    onTap: () => Navigator.of(context).pop('move:${el.id}'),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

/// Dialog for uploading a logo image (converted to 1-bit monochrome on the hub with shaded dither or crisp
/// threshold) or generating a thermal emblem banner on the spot.
class LogoCreatorDialog extends StatefulWidget {
  const LogoCreatorDialog({super.key, required this.api, required this.token});

  final PosApi api;
  final String token;

  @override
  State<LogoCreatorDialog> createState() => _LogoCreatorDialogState();
}

class _LogoCreatorDialogState extends State<LogoCreatorDialog> {
  final _title = TextEditingController(text: 'GOLDEN DRAGON');
  bool _inverted = false;
  bool _dither = true;
  bool _busy = false;
  String? _error;
  String? _uploadedB64;
  String _uploadedName = 'Uploaded logo';
  LayoutLogo? _preview;

  @override
  void initState() {
    super.initState();
    _rebuildEmblem();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _rebuildEmblem() {
    if (_uploadedB64 != null) return;
    setState(() {
      _preview = LayoutLogo.emblem(_title.text, inverted: _inverted);
      _error = null;
    });
  }

  Future<void> _pickImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, maxHeight: 600);
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final baseName = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '').trim();
      setState(() {
        _uploadedB64 = base64Encode(bytes);
        _uploadedName = baseName.isEmpty ? 'Logo' : baseName;
      });
      await _encodeUploaded();
    } on Object {
      // (its photos, or a picture that was there to pick and cannot be read: in the words the texts say it in)
      if (mounted) setState(() => _error = 'The pictures could not be opened on this device.');
    }
  }

  Future<void> _encodeUploaded() async {
    final b64 = _uploadedB64;
    if (b64 == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final encoded = await widget.api.encodeLayoutLogo(
        widget.token,
        name: _uploadedName,
        imageB64: b64,
        dither: _dither,
      );
      if (!mounted) return;
      setState(() => _preview = encoded);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _error = whyNot(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final logo = _preview;
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: const Text('Add monochrome logo'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('logo-upload-file'),
                onPressed: _busy ? null : _pickImage,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(_uploadedB64 == null ? 'Choose image file (PNG / JPEG)…' : 'Choose another image…'),
              ),
              const SizedBox(height: 12),
              if (_uploadedB64 != null) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Shaded dithering'),
                  subtitle: const Text('Off uses crisp black-and-white line art'),
                  value: _dither,
                  onChanged: _busy
                      ? null
                      : (on) {
                          setState(() => _dither = on);
                          _encodeUploaded();
                        },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() => _uploadedB64 = null);
                            _rebuildEmblem();
                          },
                    child: const Text('Use text emblem instead'),
                  ),
                ),
              ] else ...[
                TextField(
                  key: const ValueKey('logo-emblem-text'),
                  controller: _title,
                  maxLength: 14,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Or type a name or initials',
                    border: OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                  onChanged: (_) => _rebuildEmblem(),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  key: const ValueKey('logo-emblem-invert'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('White letters on black badge'),
                  value: _inverted,
                  onChanged: (on) {
                    setState(() => _inverted = on);
                    _rebuildEmblem();
                  },
                ),
              ],
              if (logo != null) ...[
                const SizedBox(height: 8),
                PaperView(
                  width: 280,
                  pages: [
                    [
                      PaperStep(
                        kind: 'bitmap',
                        gridWidth: logo.width,
                        gridHeight: logo.height,
                        bits: logo.bitsB64,
                        graphicSize: 'large',
                        align: 'center',
                      ),
                    ],
                  ],
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: TextStyle(color: scheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('logo-confirm'),
          onPressed: _busy || logo == null ? null : () => Navigator.of(context).pop(logo),
          child: const Text('Use logo'),
        ),
      ],
    );
  }
}

/// Dialog for renaming an existing paper profile.
class RenameLayoutProfileDialog extends StatefulWidget {
  const RenameLayoutProfileDialog({super.key, required this.initialName});

  final String initialName;

  @override
  State<RenameLayoutProfileDialog> createState() => _RenameLayoutProfileDialogState();
}

class _RenameLayoutProfileDialogState extends State<RenameLayoutProfileDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: const Text('Rename profile'),
      content: TextField(
        key: const ValueKey('rename-profile-input'),
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Profile name', border: OutlineInputBorder(), isDense: true),
        onSubmitted: (val) => Navigator.of(context).pop(val.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('rename-profile-save'),
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('Rename'),
        ),
      ],
    );
  }
}

/// Dialog for picking a real open or recent ticket/order on the hub to render in the live preview pane.
class PickExistingTicketDialog extends StatefulWidget {
  const PickExistingTicketDialog({super.key, required this.api, required this.initialTickets, this.selectedOrderId});

  final PosApi api;
  final List<ExistingTicketSummary> initialTickets;
  final String? selectedOrderId;

  @override
  State<PickExistingTicketDialog> createState() => _PickExistingTicketDialogState();
}

class _PickExistingTicketDialogState extends State<PickExistingTicketDialog> {
  final _search = TextEditingController();
  late List<ExistingTicketSummary> _tickets = widget.initialTickets;
  bool _refreshing = false;

  /// Why the hub could not be asked for the tickets. Said only while there are none to show: with none, "no
  /// tickets" would be said of a hub that was not asked.
  Unread? _notRead;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _notRead = null;
    });
    try {
      final fresh = await widget.api.printLayouts();
      if (!mounted || fresh == null) return;
      setState(() => _tickets = fresh.existingTickets);
    } on ApiException catch (err) {
      // the tickets the box was opened with stay
      if (mounted) setState(() => _notRead = unread(err, 'The tickets'));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  List<ExistingTicketSummary> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _tickets;
    return [
      for (final item in _tickets)
        if (item.title.toLowerCase().contains(q) ||
            item.subtitle.toLowerCase().contains(q) ||
            item.orderId.toLowerCase().contains(q))
          item,
    ];
  }

  IconData _iconFor(String orderType) => switch (orderType) {
    'delivery' => Icons.delivery_dining_outlined,
    'takeout' => Icons.shopping_bag_outlined,
    'catering' => Icons.inventory_2_outlined,
    'tab' => Icons.local_bar_outlined,
    _ => Icons.table_restaurant_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = _filtered;

    return AlertDialog(
      scrollable: onItsSide(context),
      title: const Text('Preview with existing ticket'),
      content: SizedBox(
        width: 440,
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) => TextField(
                key: const ValueKey('existing-ticket-search'),
                controller: _search,
                decoration: InputDecoration(
                  hintText: firstThatFits(
                    context,
                    const ['Table, order, guest or dish', 'Table, guest or dish'],
                    Theme.of(context).textTheme.bodyLarge,
                    box.maxWidth - 48 - 18, // (less the glass before it, and what a box keeps empty at its end)
                  ),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (val) => setState(() => _query = val),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FromTheTop(
                of: _query.trim().isEmpty ? null : _query,
                child: _tickets.isEmpty
                    ? _refreshing
                          ? const Center(child: ExpressiveLoadingIndicator())
                          : _notRead != null
                          ? NotRead.because(
                              _notRead!,
                              wordsKey: const ValueKey('existing-ticket-not-read'),
                              onAgain: _refresh,
                            )
                          : const MiddleWords(
                              icon: Icons.receipt_long_outlined,
                              words: 'No open or recent tickets with dishes are on the hub yet.',
                              wordsKey: ValueKey('existing-ticket-none'),
                            )
                    : items.isEmpty
                    ? MiddleWords(
                        icon: Icons.search_off,
                        words: 'No tickets match "$_query".',
                        wordsKey: const ValueKey('existing-ticket-no-match'),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final item = items[i];
                          final chosen = item.orderId == widget.selectedOrderId;
                          return ListTile(
                            key: ValueKey('existing-ticket:${item.orderId}'),
                            dense: true,
                            // the ticket the preview shows now is lit, with no tick (docs/one-look.md)
                            selected: chosen,
                            selectedTileColor: scheme.primaryContainer,
                            selectedColor: scheme.onPrimaryContainer,
                            leading: Icon(_iconFor(item.orderType)),
                            title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(item.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.of(context).pop(item),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}
