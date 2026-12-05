/// Customizable paper layouts and profiles (`GET/PUT /settings/print_layouts`): how kitchen tickets, guest
/// bills, paid receipts, pack sheets and bag labels are laid out on paper.
///
/// Each [LayoutProfile] belongs to a document family (`ticket`, `bill`, `pack`, `labels`), chooses a roll
/// width (`80mm` or `58mm`), states when it applies ([ProfileMatch]), and holds an ordered list of
/// [LayoutElement]s: built-in fields that can be turned on or off, resized and rearranged, alongside added
/// 2D barcodes (QR Code, PDF417, Data Matrix), monochrome logos, custom text, tip guides, dividers and
/// spacers.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'print_log.dart';
import 'print_sizes.dart';
import 'printers.dart';
import 'restaurant.dart';

const docTypeLabels = {'ticket': 'Tickets', 'bill': 'Bills & receipts', 'pack': 'Pack sheets', 'labels': 'Bag labels'};

const docTypeSingular = {'ticket': 'Ticket', 'bill': 'Bill / receipt', 'pack': 'Pack sheet', 'labels': 'Bag label'};

/// The six sizes a hub from before the scale of ten ([textSteps]) takes: what the editor offers there.
const textSizeLabels = {
  'small': 'Small',
  'normal': 'Normal',
  'medium': 'Medium',
  'tall': 'Tall',
  'large': 'Large',
  'xlarge': 'Extra large',
};

const graphicSizeLabels = {'small': 'Small', 'medium': 'Medium', 'large': 'Large', 'full': 'Full width'};

const symbologyLabels = {'qr': 'QR code', 'pdf417': 'PDF417', 'datamatrix': 'Data Matrix'};

const barcodePresetLabels = {
  'delivery_address': 'Delivery address (Maps)',
  'pay_check': 'Pay / check link',
  'order_lookup': 'Order lookup',
  'custom': 'Custom',
};

const ruleStyleLabels = {
  'dashed': 'Dashed (---)',
  'double': 'Double (===)',
  'solid': 'Solid line',
  'stars': 'Stars (* * *)',
};

const boxStyleLabels = {
  'solid': 'Solid line',
  'dashed': 'Dashed (---)',
  'double': 'Double (===)',
  'stars': 'Stars (* * *)',
  'none': 'No outline (margin only)',
};

const gridBorderLabels = {'none': 'No border', 'box': 'Outer box', 'grid': 'Full grid', 'top_bottom': 'Top & bottom'};

const gridValignLabels = {'top': 'Top', 'center': 'Middle', 'bottom': 'Bottom'};

const orderTypeLabels = {
  'dine_in': 'Dine-in',
  'takeout': 'To-go',
  'delivery': 'Delivery',
  'catering': 'Catering',
  'tab': 'Bar tab',
};

const ticketKindLabels = {
  'new': 'New send',
  'modify': 'Change',
  'void': 'Void',
  'allergy': 'Allergy',
  'moved': 'Moved table',
  'bag': 'Bag utensils',
  'bags': 'Bags changed',
};

@immutable
class LayoutFieldSpec {
  const LayoutFieldSpec({
    required this.field,
    required this.label,
    required this.about,
    this.size = 'normal',
    this.bold = false,
    this.align = 'left',
    this.invert = false,
    this.defaultEnabled = true,
    this.options = const {},
  });

  factory LayoutFieldSpec.fromJson(Map<String, dynamic> json) => LayoutFieldSpec(
    field: json['field'] as String? ?? '',
    label: json['label'] as String? ?? json['field'] as String? ?? '',
    about: json['about'] as String? ?? '',
    size: json['size'] as String? ?? 'normal',
    bold: json['bold'] == true,
    align: json['align'] as String? ?? 'left',
    invert: json['invert'] == true,
    defaultEnabled: json['default_enabled'] != false,
    options: (json['options'] as Map?)?.cast<String, dynamic>() ?? const {},
  );

  final String field;
  final String label;
  final String about;
  final String size;
  final bool bold;
  final String align;
  final bool invert;
  final bool defaultEnabled;
  final Map<String, dynamic> options;
}

@immutable
class LayoutPlaceholder {
  const LayoutPlaceholder({required this.token, required this.label, required this.about});

  factory LayoutPlaceholder.fromJson(Map<String, dynamic> json) => LayoutPlaceholder(
    token: json['token'] as String? ?? '',
    label: json['label'] as String? ?? '',
    about: json['about'] as String? ?? '',
  );

  final String token;
  final String label;
  final String about;
}

@immutable
class LayoutCatalog {
  const LayoutCatalog({
    this.fields = const {},
    this.placeholders = const [],
    this.textScale = const [],
    this.textStretches = const [],
  });

  factory LayoutCatalog.fromJson(Map<String, dynamic> json) {
    final rawFields = (json['fields'] as Map?)?.cast<String, dynamic>() ?? const {};
    return LayoutCatalog(
      fields: {
        for (final MapEntry(:key, :value) in rawFields.entries)
          if (value is List)
            key: [
              for (final item in value)
                if (item is Map) LayoutFieldSpec.fromJson(item.cast<String, dynamic>()),
            ],
      },
      placeholders: [
        for (final p in json['placeholders'] as List? ?? const [])
          if (p is Map) LayoutPlaceholder.fromJson(p.cast<String, dynamic>()),
      ],
      textScale: [...(json['text_scale'] as List? ?? const []).whereType<String>()],
      textStretches: [...(json['text_stretches'] as List? ?? const []).whereType<String>()],
    );
  }

  final Map<String, List<LayoutFieldSpec>> fields;
  final List<LayoutPlaceholder> placeholders;

  /// The steps of the scale the hub prints (`text_scale`), and what it can stretch a line by
  /// (`text_stretches`: `tall`, `wide`). Empty on a hub from before the scale, which takes [textSizeLabels].
  final List<String> textScale;
  final List<String> textStretches;

  /// The places on this app's scale ([textSteps]) the hub prints, smallest first: the stops of the editor's
  /// slider. Fewer than two is no slider.
  List<int> get textPlaces => [
    for (var place = 0; place < textSteps.length; place++)
      if (textScale.contains(textSteps[place].name)) place,
  ];

  bool get hasTextScale => textPlaces.length > 1;

  LayoutFieldSpec? specOf(String docType, String field) => fields[docType]?.where((f) => f.field == field).firstOrNull;
}

/// One 1-bit monochrome logo stored on the hub (`1` = black ink, MSB-first row-padded bytes in [bitsB64]).
@immutable
class LayoutLogo {
  const LayoutLogo({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    required this.bitsB64,
  });

  factory LayoutLogo.fromJson(Map<String, dynamic> json) => LayoutLogo(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Logo',
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    bitsB64: json['bits_b64'] as String? ?? '',
  );

  /// Generates a clean 1-bit thermal emblem banner directly in Dart from restaurant initials or a short name,
  /// so a manager can add a crisp crest without needing an external image file.
  factory LayoutLogo.emblem(String text, {String? id, bool inverted = false}) {
    final clean = text.trim().toUpperCase();
    final words = clean.isEmpty ? 'POS' : (clean.length > 14 ? clean.substring(0, 14) : clean);
    const scale = 3;
    const glyphW = 5;
    const glyphH = 7;
    const gap = 1;
    final textCols = words.length * (glyphW + gap) - gap;
    final width = math.max(96, (textCols * scale) + 32).clamp(64, 360);
    const height = 52;
    final rowBytes = (width + 7) >> 3;
    final buf = Uint8List(rowBytes * height);

    void setDot(int x, int y, bool on) {
      if (x < 0 || x >= width || y < 0 || y >= height) return;
      final idx = y * rowBytes + (x >> 3);
      final mask = 0x80 >> (x & 7);
      if (on) {
        buf[idx] |= mask;
      } else {
        buf[idx] &= ~mask;
      }
    }

    if (inverted) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final corner =
              (x < 3 && y < 3) ||
              (x >= width - 3 && y < 3) ||
              (x < 3 && y >= height - 3) ||
              (x >= width - 3 && y >= height - 3);
          if (!corner) setDot(x, y, true);
        }
      }
      // Inner white hairline frame
      for (var x = 4; x < width - 4; x++) {
        setDot(x, 4, false);
        setDot(x, height - 5, false);
      }
      for (var y = 4; y < height - 4; y++) {
        setDot(4, y, false);
        setDot(width - 5, y, false);
      }
    } else {
      for (var x = 1; x < width - 1; x++) {
        setDot(x, 1, true);
        setDot(x, 2, true);
        setDot(x, height - 2, true);
        setDot(x, height - 3, true);
      }
      for (var y = 1; y < height - 1; y++) {
        setDot(1, y, true);
        setDot(2, y, true);
        setDot(width - 2, y, true);
        setDot(width - 3, y, true);
      }
      for (var x = 5; x < width - 5; x++) {
        setDot(x, 5, true);
        setDot(x, height - 6, true);
      }
    }

    final startX = (width - textCols * scale) ~/ 2;
    const startY = (height - glyphH * scale) ~/ 2;
    final fg = !inverted;
    for (var i = 0; i < words.length; i++) {
      final rows = _glyph5x7(words[i]);
      final gx = startX + i * (glyphW + gap) * scale;
      for (var r = 0; r < glyphH; r++) {
        final bits = rows[r];
        for (var c = 0; c < glyphW; c++) {
          if ((bits & (1 << (4 - c))) != 0) {
            for (var dy = 0; dy < scale; dy++) {
              for (var dx = 0; dx < scale; dx++) {
                setDot(gx + c * scale + dx, startY + r * scale + dy, fg);
              }
            }
          }
        }
      }
    }

    return LayoutLogo(
      id: id ?? 'logo-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      name: words,
      width: width,
      height: height,
      bitsB64: base64Encode(buf),
    );
  }

  final String id;
  final String name;
  final int width;
  final int height;
  final String bitsB64;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'width': width, 'height': height, 'bits_b64': bitsB64};

  @override
  bool operator ==(Object other) =>
      other is LayoutLogo &&
      other.id == id &&
      other.name == name &&
      other.width == width &&
      other.height == height &&
      other.bitsB64 == bitsB64;

  @override
  int get hashCode => Object.hash(id, name, width, height, bitsB64);
}

/// One column inside a 2D `grid_row` element on a [LayoutProfile].
@immutable
class LayoutGridCell {
  const LayoutGridCell({required this.id, this.flex = 6, this.invert = false, this.elements = const []});

  factory LayoutGridCell.fromJson(Map<String, dynamic> json) => LayoutGridCell(
    id: json['id'] as String? ?? '',
    flex: ((json['flex'] as num?)?.toInt() ?? 6).clamp(1, 12),
    invert: json['invert'] == true,
    elements: [
      for (final sub in json['elements'] as List? ?? const [])
        if (sub is Map) LayoutElement.fromJson(sub.cast<String, dynamic>()),
    ],
  );

  final String id;
  final int flex;
  final bool invert;
  final List<LayoutElement> elements;

  LayoutGridCell copyWith({String? id, int? flex, bool? invert, List<LayoutElement>? elements}) => LayoutGridCell(
    id: id ?? this.id,
    flex: flex ?? this.flex,
    invert: invert ?? this.invert,
    elements: elements ?? [for (final el in this.elements) el.copyWith()],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'flex': flex,
    'invert': invert,
    'elements': [for (final el in elements) el.toJson()],
  };
}

/// One element on a paper profile: a built-in `field`, a 2D multi-column `grid_row`, a `box` bounding frame,
/// or a custom block (`logo`, `barcode_2d`, `custom_text`, `tip_guide`, `divider`, `spacer`).
@immutable
class LayoutElement {
  const LayoutElement({
    required this.id,
    required this.kind,
    this.enabled = true,
    this.field = '',
    this.size = 'normal',
    this.bold = false,
    this.invert = false,
    this.align = 'left',
    this.options = const {},
    this.logoId = '',
    this.symbology = 'qr',
    this.data = '{order_id}',
    this.caption = '',
    this.text = '',
    this.percents = const [18, 20, 25],
    this.tipBase = 'before_tax',
    this.tipLine = true,
    this.signatureLine = false,
    this.style = 'dashed',
    this.lines = 1,
    this.border = 'none',
    this.valign = 'top',
    this.gap = 16,
    this.margin = 12,
    this.padding = 6,
    this.collapseEmpty = true,
    this.cells = const [],
    this.elements = const [],
  });

  factory LayoutElement.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'] as String? ?? 'field';
    return LayoutElement(
      id: json['id'] as String? ?? '',
      kind: kind,
      enabled: json['enabled'] != false,
      field: json['field'] as String? ?? '',
      size: json['size'] as String? ?? 'normal',
      bold: json['bold'] == true,
      invert: json['invert'] == true,
      align: json['align'] as String? ?? 'left',
      options: (json['options'] as Map?)?.cast<String, dynamic>() ?? const {},
      logoId: json['logo_id'] as String? ?? '',
      symbology: json['symbology'] as String? ?? 'qr',
      data: json['data'] as String? ?? '{order_id}',
      caption: json['caption'] as String? ?? '',
      text: json['text'] as String? ?? '',
      percents: [
        for (final p in json['percents'] as List? ?? const [18, 20, 25])
          if (p is num) p.toInt(),
      ],
      tipBase: json['tip_base'] as String? ?? 'before_tax',
      tipLine: json['tip_line'] != false,
      signatureLine: json['signature_line'] == true,
      style: json['style'] as String? ?? (kind == 'box' ? 'solid' : 'dashed'),
      lines: (json['lines'] as num?)?.toInt() ?? 1,
      border: json['border'] as String? ?? 'none',
      valign: json['valign'] as String? ?? 'top',
      gap: ((json['gap'] as num?)?.toInt() ?? 16).clamp(0, 32),
      margin: ((json['margin'] as num?)?.toInt() ?? 12).clamp(0, 96),
      padding: ((json['padding'] as num?)?.toInt() ?? (kind == 'box' ? 12 : 6)).clamp(0, kind == 'box' ? 36 : 16),
      collapseEmpty: json['collapse_empty'] != false,
      cells: [
        for (final c in json['cells'] as List? ?? const [])
          if (c is Map) LayoutGridCell.fromJson(c.cast<String, dynamic>()),
      ],
      elements: [
        for (final s in json['elements'] as List? ?? const [])
          if (s is Map) LayoutElement.fromJson(s.cast<String, dynamic>()),
      ],
    );
  }

  final String id;
  final String kind;
  final bool enabled;
  final String field;
  final String size;
  final bool bold;
  final bool invert;
  final String align;
  final Map<String, dynamic> options;
  final String logoId;
  final String symbology;
  final String data;
  final String caption;
  final String text;
  final List<int> percents;
  final String tipBase;
  final bool tipLine;
  final bool signatureLine;
  final String style;
  final int lines;
  final String border;
  final String valign;
  final int gap;
  final int margin;
  final int padding;
  final bool collapseEmpty;
  final List<LayoutGridCell> cells;
  final List<LayoutElement> elements;

  bool get isField => kind == 'field';
  bool get isGrid => kind == 'grid_row';
  bool get isBox => kind == 'box';

  /// Whether this 2D barcode encodes or links to a delivery order's street address.
  bool get usesDeliveryAddress =>
      data.contains('{address}') || data.contains('{address_url}') || data.contains('{maps_url}');

  /// Which preset option this 2D barcode matches (`delivery_address`, `pay_check`, `order_lookup` or `custom`).
  String get barcodePreset {
    final trimmed = data.trim();
    if (trimmed == '{maps_url}' || trimmed == 'https://maps.google.com/?q={address_url}' || trimmed == '{address}') {
      return 'delivery_address';
    }
    if (trimmed == 'https://pay.pos.local/{order_id}?due={due}') return 'pay_check';
    if (trimmed == 'ORD:{order_id}') return 'order_lookup';
    return 'custom';
  }

  LayoutElement copyWith({
    bool? enabled,
    String? size,
    bool? bold,
    bool? invert,
    String? align,
    Map<String, dynamic>? options,
    String? logoId,
    String? symbology,
    String? data,
    String? caption,
    String? text,
    List<int>? percents,
    String? tipBase,
    bool? tipLine,
    bool? signatureLine,
    String? style,
    int? lines,
    String? border,
    String? valign,
    int? gap,
    int? margin,
    int? padding,
    bool? collapseEmpty,
    List<LayoutGridCell>? cells,
    List<LayoutElement>? elements,
  }) => LayoutElement(
    id: id,
    kind: kind,
    enabled: enabled ?? this.enabled,
    field: field,
    size: size ?? this.size,
    bold: bold ?? this.bold,
    invert: invert ?? this.invert,
    align: align ?? this.align,
    options: options ?? this.options,
    logoId: logoId ?? this.logoId,
    symbology: symbology ?? this.symbology,
    data: data ?? this.data,
    caption: caption ?? this.caption,
    text: text ?? this.text,
    percents: percents ?? this.percents,
    tipBase: tipBase ?? this.tipBase,
    tipLine: tipLine ?? this.tipLine,
    signatureLine: signatureLine ?? this.signatureLine,
    style: style ?? this.style,
    lines: lines ?? this.lines,
    border: border ?? this.border,
    valign: valign ?? this.valign,
    gap: gap ?? this.gap,
    margin: margin ?? this.margin,
    padding: padding ?? this.padding,
    collapseEmpty: collapseEmpty ?? this.collapseEmpty,
    cells: cells ?? [for (final c in this.cells) c.copyWith()],
    elements: elements ?? [for (final s in this.elements) s.copyWith()],
  );

  Map<String, dynamic> toJson() => switch (kind) {
    'grid_row' => {
      'id': id,
      'kind': 'grid_row',
      'enabled': enabled,
      'border': border,
      'valign': valign,
      'gap': gap,
      'padding': padding,
      'collapse_empty': collapseEmpty,
      'cells': [for (final c in cells) c.toJson()],
    },
    'box' => {
      'id': id,
      'kind': 'box',
      'enabled': enabled,
      'style': style,
      'margin': margin,
      'padding': padding,
      'invert': invert,
      'collapse_empty': collapseEmpty,
      'elements': [for (final s in elements) s.toJson()],
    },
    'field' => {
      'id': id,
      'kind': 'field',
      'field': field,
      'enabled': enabled,
      'size': size,
      'bold': bold,
      'invert': invert,
      'align': align,
      if (options.isNotEmpty) 'options': options,
    },
    'logo' => {'id': id, 'kind': 'logo', 'enabled': enabled, 'logo_id': logoId, 'size': size, 'align': align},
    'barcode_2d' => {
      'id': id,
      'kind': 'barcode_2d',
      'enabled': enabled,
      'symbology': symbology,
      'data': data,
      'caption': caption,
      'size': size,
      'align': align,
    },
    'custom_text' => {
      'id': id,
      'kind': 'custom_text',
      'enabled': enabled,
      'text': text,
      'size': size,
      'bold': bold,
      'invert': invert,
      'align': align,
    },
    'tip_guide' => {
      'id': id,
      'kind': 'tip_guide',
      'enabled': enabled,
      'percents': percents,
      'tip_base': tipBase,
      'tip_line': tipLine,
      'signature_line': signatureLine,
      'size': size,
      'align': align,
    },
    'divider' => {'id': id, 'kind': 'divider', 'enabled': enabled, 'style': style},
    _ => {'id': id, 'kind': 'spacer', 'enabled': enabled, 'lines': lines},
  };
}

/// When a conditional [LayoutProfile] applies instead of its document type's default profile.
@immutable
class ProfileMatch {
  const ProfileMatch({
    this.orderTypes = const [],
    this.stations = const [],
    this.ticketKinds = const [],
    this.bagCopy,
    this.paymentState = 'any',
  });

  factory ProfileMatch.fromJson(Map<String, dynamic> json) => ProfileMatch(
    orderTypes: [for (final o in json['order_types'] as List? ?? const []) '$o'],
    stations: [for (final s in json['stations'] as List? ?? const []) '$s'],
    ticketKinds: [for (final k in json['ticket_kinds'] as List? ?? const []) '$k'],
    bagCopy: json['bag_copy'] as bool?,
    paymentState: json['payment_state'] as String? ?? 'any',
  );

  final List<String> orderTypes;
  final List<String> stations;
  final List<String> ticketKinds;
  final bool? bagCopy;
  final String paymentState;

  ProfileMatch copyWith({
    List<String>? orderTypes,
    List<String>? stations,
    List<String>? ticketKinds,
    Object? bagCopy = _unset,
    String? paymentState,
  }) => ProfileMatch(
    orderTypes: orderTypes ?? this.orderTypes,
    stations: stations ?? this.stations,
    ticketKinds: ticketKinds ?? this.ticketKinds,
    bagCopy: identical(bagCopy, _unset) ? this.bagCopy : bagCopy as bool?,
    paymentState: paymentState ?? this.paymentState,
  );

  static const _unset = Object();

  String describe({required String docType, required bool isDefault, Map<String, String> stationNames = const {}}) {
    if (isDefault) {
      return switch (docType) {
        'ticket' => 'Default for kitchen & station tickets',
        'bill' => 'Default for guest bills & receipts',
        'pack' => 'Default for catering & to-go pack sheets',
        _ => 'Default for bag labels',
      };
    }
    final parts = <String>[];
    if (docType == 'bill' && paymentState != 'any') {
      parts.add(paymentState == 'paid' ? 'Paid checks (receipts)' : 'Unpaid checks (bills)');
    }
    if (orderTypes.isNotEmpty) {
      parts.add(orderTypes.map((o) => orderTypeLabels[o] ?? o).join(', '));
    }
    if (docType == 'ticket' && stations.isNotEmpty) {
      parts.add('At ${stations.map((s) => stationNames[s] ?? s).join(', ')}');
    }
    if (docType == 'ticket' && bagCopy != null) {
      parts.add(bagCopy! ? 'Takeout bag copy only' : 'Cooking stations only');
    }
    if (docType == 'ticket' && ticketKinds.isNotEmpty) {
      parts.add(ticketKinds.map((k) => ticketKindLabels[k] ?? k).join(', '));
    }
    return parts.isEmpty ? 'Matches all ${docTypeLabels[docType]?.toLowerCase() ?? 'papers'}' : parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'order_types': orderTypes,
    'stations': stations,
    'ticket_kinds': ticketKinds,
    'bag_copy': bagCopy,
    'payment_state': paymentState,
  };
}

int _idCounter = 0;
String _nextGridUid(String prefix) =>
    '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${(++_idCounter).toRadixString(36)}';

List<LayoutGridCell> _balancedFlex(List<LayoutGridCell> cells) {
  if (cells.isEmpty) return cells;
  final n = cells.length;
  final base = (12 ~/ n).clamp(1, 12);
  final rem = 12 - base * n;
  return [for (final (i, c) in cells.indexed) c.copyWith(flex: i == n - 1 ? base + rem : base)];
}

@immutable
class LayoutProfile {
  const LayoutProfile({
    required this.id,
    required this.name,
    required this.docType,
    this.enabled = true,
    this.isDefault = false,
    this.paperWidth = '80mm',
    this.match = const ProfileMatch(),
    this.elements = const [],
  });

  factory LayoutProfile.fromJson(Map<String, dynamic> json) => LayoutProfile(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    docType: json['doc_type'] as String? ?? 'ticket',
    enabled: json['enabled'] != false,
    isDefault: json['is_default'] == true,
    paperWidth: json['paper_width'] as String? ?? '80mm',
    match: json['match'] is Map
        ? ProfileMatch.fromJson((json['match'] as Map).cast<String, dynamic>())
        : const ProfileMatch(),
    elements: [
      for (final el in json['elements'] as List? ?? const [])
        if (el is Map) LayoutElement.fromJson(el.cast<String, dynamic>()),
    ],
  );

  final String id;
  final String name;
  final String docType;
  final bool enabled;
  final bool isDefault;
  final String paperWidth;
  final ProfileMatch match;
  final List<LayoutElement> elements;

  static LayoutElement? _findInList(List<LayoutElement> list, String elementId) {
    for (final el in list) {
      if (el.id == elementId) return el;
      if (el.isBox) {
        final hit = _findInList(el.elements, elementId);
        if (hit != null) return hit;
      } else if (el.isGrid) {
        for (final cell in el.cells) {
          final hit = _findInList(cell.elements, elementId);
          if (hit != null) return hit;
        }
      }
    }
    return null;
  }

  /// Finds any element by [elementId], whether top-level or nested inside a `box` or `grid_row` cell.
  LayoutElement? findElement(String elementId) => _findInList(elements, elementId);

  static (List<LayoutElement>, bool) _updateInList(
    List<LayoutElement> list,
    String elementId,
    LayoutElement Function(LayoutElement current) edit,
  ) {
    var changed = false;
    final next = <LayoutElement>[];
    for (final el in list) {
      if (el.id == elementId) {
        next.add(edit(el));
        changed = true;
      } else if (el.isBox) {
        final (subNext, subChanged) = _updateInList(el.elements, elementId, edit);
        if (subChanged) changed = true;
        next.add(subChanged ? el.copyWith(elements: subNext) : el);
      } else if (el.isGrid) {
        var cellChanged = false;
        final nextCells = <LayoutGridCell>[];
        for (final cell in el.cells) {
          final (subNext, subChanged) = _updateInList(cell.elements, elementId, edit);
          if (subChanged) {
            cellChanged = true;
            changed = true;
          }
          nextCells.add(subChanged ? cell.copyWith(elements: subNext) : cell);
        }
        next.add(cellChanged ? el.copyWith(cells: nextCells) : el);
      } else {
        next.add(el);
      }
    }
    return (next, changed);
  }

  /// Updates an element by [elementId] anywhere in the profile (top-level, inside a `box`, or inside a grid cell).
  LayoutProfile updateElementById(String elementId, LayoutElement Function(LayoutElement current) edit) {
    final (next, changed) = _updateInList(elements, elementId, edit);
    return changed ? copyWith(elements: next) : this;
  }

  static List<LayoutElement> _collectFields(LayoutElement el) {
    if (el.isField) return [el];
    if (el.isBox) return [for (final s in el.elements) ..._collectFields(s)];
    if (el.isGrid) {
      return [
        for (final c in el.cells)
          for (final s in c.elements) ..._collectFields(s),
      ];
    }
    return const [];
  }

  static List<LayoutElement> _removeInList(List<LayoutElement> list, String elementId) {
    final next = <LayoutElement>[];
    for (final el in list) {
      if (el.id == elementId) {
        next.addAll(_collectFields(el));
      } else if (el.isBox) {
        next.add(el.copyWith(elements: _removeInList(el.elements, elementId)));
      } else if (el.isGrid) {
        next.add(
          el.copyWith(cells: [for (final c in el.cells) c.copyWith(elements: _removeInList(c.elements, elementId))]),
        );
      } else {
        next.add(el);
      }
    }
    return next;
  }

  /// Removes a non-field custom element anywhere in the profile. Removing a `grid_row` or `box` unwraps any
  /// built-in fields inside it back to full-width rows so built-in fields are never lost.
  LayoutProfile removeCustomElement(String elementId) => copyWith(elements: _removeInList(elements, elementId));

  static (LayoutElement?, List<LayoutElement>) _extractLeafInList(
    List<LayoutElement> list,
    String elementId, {
    String? preserveGridId,
  }) {
    LayoutElement? picked;
    final remaining = <LayoutElement>[];
    for (final el in list) {
      if (picked == null && el.id == elementId) {
        if (el.isGrid || el.isBox) {
          remaining.add(el);
        } else {
          picked = el;
        }
        continue;
      }
      if (picked == null && el.isBox) {
        final (subPicked, subRem) = _extractLeafInList(el.elements, elementId, preserveGridId: preserveGridId);
        if (subPicked != null) {
          picked = subPicked;
          remaining.add(el.copyWith(elements: subRem));
        } else {
          remaining.add(el);
        }
      } else if (picked == null && el.isGrid) {
        var foundHere = false;
        final keptCells = <LayoutGridCell>[];
        for (final c in el.cells) {
          final (subPicked, subKept) = _extractLeafInList(c.elements, elementId, preserveGridId: preserveGridId);
          if (subPicked != null) {
            picked = subPicked;
            foundHere = true;
          }
          if (subKept.isNotEmpty || !foundHere || el.id == preserveGridId) {
            keptCells.add(c.copyWith(elements: subKept));
          }
        }
        if (!foundHere) {
          remaining.add(el);
        } else if (el.id == preserveGridId) {
          final nonEmpty = [
            for (final c in keptCells)
              if (c.elements.isNotEmpty || c.invert) c,
          ];
          remaining.add(el.copyWith(cells: nonEmpty.isEmpty ? keptCells : nonEmpty));
        } else {
          final nonEmpty = [
            for (final c in keptCells)
              if (c.elements.isNotEmpty || c.invert) c,
          ];
          if (nonEmpty.isEmpty) {
            // Grid became completely empty when its last item was dragged elsewhere: drop empty shell.
          } else if (nonEmpty.length == 1 && el.border == 'none' && !nonEmpty.first.invert) {
            // Unwrap single remaining unstyled column back to normal rows.
            remaining.addAll(nonEmpty.first.elements);
          } else {
            remaining.add(el.copyWith(cells: _balancedFlex(nonEmpty)));
          }
        }
      } else {
        remaining.add(el);
      }
    }
    return (picked, remaining);
  }

  /// Extracts a movable leaf element (non-grid, non-box) by [elementId], cleaning up any 2-column grid that
  /// was left with a single unstyled column after its partner was dragged out.
  (LayoutElement?, List<LayoutElement>) _extractLeaf(String elementId, {String? preserveGridId}) =>
      _extractLeafInList(elements, elementId, preserveGridId: preserveGridId);

  static (LayoutElement?, List<LayoutElement>) _extractGridInList(List<LayoutElement> list, String gridId) {
    LayoutElement? picked;
    final remaining = <LayoutElement>[];
    for (final el in list) {
      if (picked == null && el.id == gridId && el.isGrid) {
        picked = el;
      } else if (picked == null && el.isBox) {
        final (subPicked, subRem) = _extractGridInList(el.elements, gridId);
        if (subPicked != null) {
          picked = subPicked;
          remaining.add(el.copyWith(elements: subRem));
        } else {
          remaining.add(el);
        }
      } else {
        remaining.add(el);
      }
    }
    return (picked, remaining);
  }

  static String? _containingGridId(List<LayoutElement> list, String targetId) {
    for (final el in list) {
      if (el.isGrid) {
        if (el.id == targetId || el.cells.any((c) => c.elements.any((s) => s.id == targetId))) return el.id;
      } else if (el.isBox) {
        final hit = _containingGridId(el.elements, targetId);
        if (hit != null) return hit;
      }
    }
    return null;
  }

  static (List<LayoutElement>, bool) _placeSideBySideInList(
    List<LayoutElement> list,
    LayoutElement dragged,
    String targetId, {
    required bool placeBefore,
  }) {
    final next = <LayoutElement>[];
    var placed = false;
    for (final el in list) {
      if (!placed && el.id == targetId && !el.isBox) {
        if (el.isGrid) {
          final nonEmpty = [
            for (final c in el.cells)
              if (c.elements.isNotEmpty || c.invert) c,
          ];
          final baseCells = nonEmpty.isEmpty ? el.cells : nonEmpty;
          if (baseCells.length >= 4) {
            next.add(el);
            continue;
          }
          final newCell = LayoutGridCell(id: _nextGridUid('cell'), flex: 6, elements: [dragged]);
          final merged = placeBefore ? [newCell, ...baseCells] : [...baseCells, newCell];
          next.add(el.copyWith(cells: _balancedFlex(merged)));
          placed = true;
        } else {
          final c1 = LayoutGridCell(id: _nextGridUid('cell'), flex: 6, elements: [placeBefore ? dragged : el]);
          final c2 = LayoutGridCell(id: _nextGridUid('cell'), flex: 6, elements: [placeBefore ? el : dragged]);
          next.add(LayoutElement(id: _nextGridUid('grid'), kind: 'grid_row', cells: [c1, c2]));
          placed = true;
        }
      } else if (!placed && el.isGrid && el.cells.any((c) => c.elements.any((s) => s.id == targetId))) {
        final baseCells = [
          for (final c in el.cells)
            if (c.elements.isNotEmpty || c.invert) c,
        ];
        if (baseCells.length >= 4) {
          next.add(el);
          continue;
        }
        final cellIdx = baseCells.indexWhere((c) => c.elements.any((s) => s.id == targetId));
        final insertIdx = placeBefore ? math.max(0, cellIdx) : math.min(baseCells.length, cellIdx + 1);
        final newCell = LayoutGridCell(id: _nextGridUid('cell'), flex: 6, elements: [dragged]);
        final merged = [...baseCells]..insert(insertIdx, newCell);
        next.add(el.copyWith(cells: _balancedFlex(merged)));
        placed = true;
      } else if (!placed && el.isBox) {
        final (subNext, subPlaced) = _placeSideBySideInList(el.elements, dragged, targetId, placeBefore: placeBefore);
        if (subPlaced) placed = true;
        next.add(subPlaced ? el.copyWith(elements: subNext) : el);
      } else {
        next.add(el);
      }
    }
    return (next, placed);
  }

  /// Places [draggedId] side-by-side (left when [placeBefore] is true, right when false) beside
  /// [targetId], creating a 2-column `grid_row` or adding a column (up to 4) to an existing `grid_row`.
  LayoutProfile placeSideBySide(String draggedId, String targetId, {required bool placeBefore}) {
    if (draggedId == targetId) return this;
    final targetCheck = findElement(targetId);
    if (targetCheck == null || targetCheck.isBox) return this;
    if (targetCheck.isGrid && targetCheck.cells.length >= 4) return this;
    final targetGridId = _containingGridId(elements, targetId);
    final (dragged, rest) = _extractLeaf(draggedId, preserveGridId: targetGridId);
    if (dragged == null) return this;
    final (next, placed) = _placeSideBySideInList(rest, dragged, targetId, placeBefore: placeBefore);
    return placed ? copyWith(elements: next) : this;
  }

  /// Stacks [draggedId] vertically inside [cellId] of [gridId] (at [insertAt] or at the bottom of the cell).
  LayoutProfile stackInCell(String draggedId, String gridId, String cellId, {int? insertAt}) {
    final (dragged, rest) = _extractLeaf(draggedId, preserveGridId: gridId);
    if (dragged == null) return this;
    var placed = false;
    final (next, _) = _updateInList(rest, gridId, (el) {
      if (!el.isGrid) return el;
      final nextCells = <LayoutGridCell>[];
      for (final c in el.cells) {
        if (c.id == cellId) {
          final list = [...c.elements];
          final idx = insertAt == null ? list.length : insertAt.clamp(0, list.length);
          list.insert(idx, dragged);
          nextCells.add(c.copyWith(elements: list));
          placed = true;
        } else {
          nextCells.add(c);
        }
      }
      return el.copyWith(cells: nextCells);
    });
    return placed ? copyWith(elements: next) : this;
  }

  /// Reorders an element within a cell (`delta` is `-1` for up, `+1` for down).
  LayoutProfile moveInCell(String gridId, String cellId, int from, int to) {
    return updateElementById(gridId, (el) {
      if (!el.isGrid) return el;
      return el.copyWith(
        cells: [
          for (final c in el.cells)
            if (c.id == cellId && from >= 0 && from < c.elements.length && to >= 0 && to < c.elements.length)
              () {
                final list = [...c.elements];
                final item = list.removeAt(from);
                list.insert(to, item);
                return c.copyWith(elements: list);
              }()
            else
              c,
        ],
      );
    });
  }

  /// Places [draggedId] (a leaf element or a `grid_row`) inside bounding box [boxId].
  LayoutProfile putInBox(String draggedId, String boxId, {int? insertAt}) {
    if (draggedId == boxId) return this;
    final boxCheck = findElement(boxId);
    final cand = findElement(draggedId);
    if (boxCheck == null || !boxCheck.isBox || cand == null || cand.isBox) return this;

    final (dragged, rest) = cand.isGrid ? _extractGridInList(elements, draggedId) : _extractLeaf(draggedId);
    if (dragged == null) return this;

    var placed = false;
    final (next, _) = _updateInList(rest, boxId, (box) {
      if (!box.isBox) return box;
      final list = [...box.elements];
      final idx = insertAt == null ? list.length : insertAt.clamp(0, list.length);
      list.insert(idx, dragged);
      placed = true;
      return box.copyWith(elements: list);
    });
    return placed ? copyWith(elements: next) : this;
  }

  /// Reorders a child element within bounding box [boxId].
  LayoutProfile moveInBox(String boxId, int from, int to) {
    return updateElementById(boxId, (box) {
      if (!box.isBox || from < 0 || from >= box.elements.length || to < 0 || to >= box.elements.length || from == to) {
        return box;
      }
      final list = [...box.elements];
      final moved = list.removeAt(from);
      list.insert(to, moved);
      return box.copyWith(elements: list);
    });
  }

  /// Unboxes [boxId], keeping all elements inside it right where the box stood without deleting any of them.
  LayoutProfile unboxElement(String boxId) {
    final next = <LayoutElement>[];
    for (final el in elements) {
      if (el.id == boxId && el.isBox) {
        next.addAll(el.elements);
      } else {
        next.add(el);
      }
    }
    return copyWith(elements: next);
  }

  /// Moves any element (top-level `grid_row` or `box`, nested `grid_row` inside a `box`, or leaf element
  /// anywhere) to a full-width top-level row before `beforeRowId` (or at the end when `beforeRowId` is null).
  LayoutProfile moveToFullWidthRow(String draggedId, {String? beforeRowId}) {
    if (draggedId == beforeRowId) return this;
    final topIdx = elements.indexWhere((e) => e.id == draggedId);
    if (topIdx >= 0 && (elements[topIdx].isGrid || elements[topIdx].isBox)) {
      final list = [...elements];
      final row = list.removeAt(topIdx);
      final targetIdx = beforeRowId == null ? list.length : list.indexWhere((e) => e.id == beforeRowId);
      list.insert(targetIdx < 0 ? list.length : targetIdx, row);
      return copyWith(elements: list);
    }
    final cand = findElement(draggedId);
    if (cand == null || cand.isBox) return this;
    final (dragged, rest) = cand.isGrid ? _extractGridInList(elements, draggedId) : _extractLeaf(draggedId);
    if (dragged == null) return this;
    final list = [...rest];
    final targetIdx = beforeRowId == null ? list.length : list.indexWhere((e) => e.id == beforeRowId);
    list.insert(targetIdx < 0 ? list.length : targetIdx, dragged);
    return copyWith(elements: list);
  }

  static List<LayoutElement> _unsplitGridInList(List<LayoutElement> list, String gridId) {
    final next = <LayoutElement>[];
    for (final el in list) {
      if (el.id == gridId && el.isGrid) {
        for (final c in el.cells) {
          next.addAll(c.elements);
        }
      } else if (el.isBox) {
        next.add(el.copyWith(elements: _unsplitGridInList(el.elements, gridId)));
      } else {
        next.add(el);
      }
    }
    return next;
  }

  /// Unsplits [gridId], placing all elements from its columns back as sequential rows.
  LayoutProfile unsplitGridRow(String gridId) => copyWith(elements: _unsplitGridInList(elements, gridId));

  /// Adds an empty column to [gridId] (up to 4 columns) and balances column widths.
  LayoutProfile addGridColumn(String gridId) {
    return updateElementById(gridId, (el) {
      if (!el.isGrid || el.cells.length >= 4) return el;
      final added = LayoutGridCell(id: _nextGridUid('cell'), flex: 4);
      return el.copyWith(cells: _balancedFlex([...el.cells, added]));
    });
  }

  static List<LayoutElement> _removeGridColInList(List<LayoutElement> list, String gridId, String cellId) {
    final next = <LayoutElement>[];
    for (final el in list) {
      if (el.id == gridId && el.isGrid) {
        final rescued = <LayoutElement>[];
        final kept = <LayoutGridCell>[];
        for (final c in el.cells) {
          if (c.id == cellId) {
            rescued.addAll(c.elements);
          } else {
            kept.add(c);
          }
        }
        if (kept.length >= 2) {
          next.add(el.copyWith(cells: _balancedFlex(kept)));
        } else if (kept.length == 1) {
          next.addAll(kept.first.elements);
        }
        next.addAll(rescued);
      } else if (el.isBox) {
        next.add(el.copyWith(elements: _removeGridColInList(el.elements, gridId, cellId)));
      } else {
        next.add(el);
      }
    }
    return next;
  }

  /// Removes column [cellId] from [gridId], keeping any elements inside it as rows right below.
  LayoutProfile removeGridColumn(String gridId, String cellId) =>
      copyWith(elements: _removeGridColInList(elements, gridId, cellId));

  /// Updates the `flex` weights of two adjacent columns (`leftCellIndex` and `leftCellIndex + 1`).
  LayoutProfile resizeGridColumns(String gridId, int leftCellIndex, int leftFlex, int rightFlex) {
    return updateElementById(gridId, (el) {
      if (!el.isGrid || leftCellIndex < 0 || leftCellIndex + 1 >= el.cells.length) return el;
      final list = [...el.cells];
      list[leftCellIndex] = list[leftCellIndex].copyWith(flex: leftFlex.clamp(1, 11));
      list[leftCellIndex + 1] = list[leftCellIndex + 1].copyWith(flex: rightFlex.clamp(1, 11));
      return el.copyWith(cells: list);
    });
  }

  /// Applies a width ratio preset (`flexes`, e.g. `[4, 8]` for 33% / 67%) to [gridId].
  LayoutProfile applyGridFlexPreset(String gridId, List<int> flexes) {
    return updateElementById(gridId, (el) {
      if (!el.isGrid || el.cells.isEmpty) return el;
      if (flexes.length != el.cells.length) return el.copyWith(cells: _balancedFlex(el.cells));
      return el.copyWith(cells: [for (final (i, c) in el.cells.indexed) c.copyWith(flex: flexes[i].clamp(1, 12))]);
    });
  }

  LayoutProfile copyWith({
    String? id,
    String? name,
    String? docType,
    bool? enabled,
    bool? isDefault,
    String? paperWidth,
    ProfileMatch? match,
    List<LayoutElement>? elements,
  }) => LayoutProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    docType: docType ?? this.docType,
    enabled: enabled ?? this.enabled,
    isDefault: isDefault ?? this.isDefault,
    paperWidth: paperWidth ?? this.paperWidth,
    match: match ?? this.match,
    elements: elements ?? this.elements,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'doc_type': docType,
    'enabled': enabled,
    'is_default': isDefault,
    'paper_width': paperWidth,
    'match': match.toJson(),
    'elements': [for (final el in elements) el.toJson()],
  };
}

@immutable
class LayoutStation {
  const LayoutStation({required this.code, required this.name});

  factory LayoutStation.fromJson(Map<String, dynamic> json) =>
      LayoutStation(code: json['code'] as String? ?? '', name: json['name'] as String? ?? '');

  final String code;
  final String name;
}

@immutable
class ExistingTicketSummary {
  const ExistingTicketSummary({
    required this.orderId,
    required this.title,
    this.subtitle = '',
    this.orderType = 'dine_in',
    this.status = 'open',
    this.stations = const [],
  });

  factory ExistingTicketSummary.fromJson(Map<String, dynamic> json) => ExistingTicketSummary(
    orderId: json['order_id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    subtitle: json['subtitle'] as String? ?? '',
    orderType: json['order_type'] as String? ?? 'dine_in',
    status: json['status'] as String? ?? 'open',
    stations: [for (final s in json['stations'] as List? ?? const []) '$s'],
  );

  final String orderId;
  final String title;
  final String subtitle;
  final String orderType;
  final String status;
  final List<String> stations;
}

@immutable
class PrintLayoutsSettings {
  const PrintLayoutsSettings({
    required this.profiles,
    this.logos = const [],
    this.printers = const [],
    this.stations = const [],
    this.existingTickets = const [],
    this.catalog = const LayoutCatalog(),
    this.defaults = const [],
    this.restaurant,
  });

  factory PrintLayoutsSettings.fromJson(Map<String, dynamic> json) => PrintLayoutsSettings(
    restaurant: json['restaurant'] is Map
        ? RestaurantDetails.fromJson((json['restaurant'] as Map).cast<String, dynamic>())
        : null,
    profiles: [
      for (final p in json['profiles'] as List? ?? const [])
        if (p is Map) LayoutProfile.fromJson(p.cast<String, dynamic>()),
    ],
    logos: [
      for (final l in json['logos'] as List? ?? const [])
        if (l is Map) LayoutLogo.fromJson(l.cast<String, dynamic>()),
    ],
    printers: [
      for (final p in json['printers'] as List? ?? const [])
        if (p is Map) BillPrinter.fromJson(p.cast<String, dynamic>()),
    ],
    stations: [
      for (final s in json['stations'] as List? ?? const [])
        if (s is Map) LayoutStation.fromJson(s.cast<String, dynamic>()),
    ],
    existingTickets: [
      for (final t in json['existing_tickets'] as List? ?? const [])
        if (t is Map) ExistingTicketSummary.fromJson(t.cast<String, dynamic>()),
    ],
    catalog: json['catalog'] is Map
        ? LayoutCatalog.fromJson((json['catalog'] as Map).cast<String, dynamic>())
        : const LayoutCatalog(),
    defaults: [
      for (final p in json['defaults'] as List? ?? const [])
        if (p is Map) LayoutProfile.fromJson(p.cast<String, dynamic>()),
    ],
  );

  final List<LayoutProfile> profiles;
  final List<LayoutLogo> logos;
  final List<BillPrinter> printers;
  final List<LayoutStation> stations;
  final List<ExistingTicketSummary> existingTickets;
  final LayoutCatalog catalog;
  final List<LayoutProfile> defaults;

  /// What a sample says of the restaurant: the location's own details, or ones the hub made up while it has
  /// none ([RestaurantDetails.madeUp]). Null from a hub older than the details.
  final RestaurantDetails? restaurant;

  Map<String, String> get stationNames => {for (final s in stations) s.code: s.name};

  /// How many profiles have custom edits compared to their document type's standard elements.
  int get customizedCount {
    final stdByType = {
      for (final d in defaults)
        if (d.isDefault) d.docType: jsonEncode([for (final e in d.elements) e.toJson()]),
    };
    var count = 0;
    for (final p in profiles) {
      final std = stdByType[p.docType];
      final now = jsonEncode([for (final e in p.elements) e.toJson()]);
      if (p.paperWidth != '80mm' || (std != null && std != now)) count++;
    }
    return count;
  }
}

/// Deterministic fallback 2D matrix preview for offline/0-ms rendering before the hub's exact matrix arrives.
PaperStep fallbackBarcodeStep(LayoutElement el, String resolvedData) {
  final sym = el.symbology;
  final cols = sym == 'pdf417' ? 52 : (sym == 'datamatrix' ? 18 : 21);
  final rows = sym == 'pdf417' ? 8 : (sym == 'datamatrix' ? 18 : 21);
  final rowBytes = (cols + 7) >> 3;
  final buf = Uint8List(rowBytes * rows);

  void mark(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return;
    buf[r * rowBytes + (c >> 3)] |= 0x80 >> (c & 7);
  }

  var hash = 2166136261;
  for (final unit in resolvedData.codeUnits) {
    hash = ((hash ^ unit) * 16777619) & 0x7fffffff;
  }

  if (sym == 'qr') {
    void finder(int top, int left) {
      for (var r = 0; r < 7; r++) {
        for (var c = 0; c < 7; c++) {
          if (r == 0 || r == 6 || c == 0 || c == 6 || (r >= 2 && r <= 4 && c >= 2 && c <= 4)) {
            mark(top + r, left + c);
          }
        }
      }
    }

    finder(0, 0);
    finder(0, cols - 7);
    finder(rows - 7, 0);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final inFinder = (r < 8 && c < 8) || (r < 8 && c >= cols - 8) || (r >= rows - 8 && c < 8);
        if (!inFinder && ((hash + r * 31 + c * 17) % 3 == 0)) mark(r, c);
      }
    }
  } else if (sym == 'datamatrix') {
    for (var i = 0; i < cols; i++) {
      mark(rows - 1, i);
      mark(i, 0);
      if (i.isEven) mark(0, i);
      if (i.isOdd) mark(i, cols - 1);
    }
    for (var r = 1; r < rows - 1; r++) {
      for (var c = 1; c < cols - 1; c++) {
        if ((hash + r * 23 + c * 13) % 2 == 0) mark(r, c);
      }
    }
  } else {
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < 6; c++) {
        if (c < 4 || c.isEven) mark(r, c);
        if (c < 4 || c.isOdd) mark(r, cols - 1 - c);
      }
      for (var c = 7; c < cols - 7; c++) {
        if ((hash + r * 19 + c * 11) % 3 != 0) mark(r, c);
      }
    }
  }

  return PaperStep(
    kind: 'barcode',
    sym: sym,
    text: resolvedData,
    graphicSize: el.size,
    align: el.align,
    gridWidth: cols,
    gridHeight: rows,
    bits: base64Encode(buf),
  );
}

/// Instant 0-ms preview builder in Dart so toggling switches, dragging rows, changing sizes or editing text
/// redraws `PaperView` immediately without waiting on a round-trip. [restaurant] is what the sample says of
/// the restaurant, as the hub's own sample does ([PrintLayoutsSettings.restaurant]); without it (a hub older
/// than the restaurant's details), a made-up one.
List<List<PaperStep>> buildInstantPreview(
  LayoutProfile profile,
  List<LayoutLogo> logos, {
  String? scenario,
  Map<String, PaperStep> cachedBarcodes = const {},
  RestaurantDetails? restaurant,
}) {
  final place = restaurant ?? RestaurantDetails.sample;
  final cols = profile.paperWidth == '58mm' ? 32 : 48;
  final logosById = {for (final l in logos) l.id: l};
  final otypes = profile.match.orderTypes;
  final effScenario =
      scenario ??
      switch (profile.docType) {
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

  final sampleAddress = switch (profile.docType) {
    'pack' => '500 Atlantic Ave, Floor 4, Boston, MA 02210',
    'labels' => '74 Elm Street, Apt 3B, Winchester, MA 01890',
    _ => effScenario == 'delivery' ? '74 Elm Street, Apt 3B, Winchester, MA 01890' : '',
  };
  final encodedAddress = sampleAddress.isEmpty ? '' : Uri.encodeQueryComponent(sampleAddress);

  final sampleTotal = switch (profile.docType) {
    'pack' => '245.00',
    'bill' => effScenario == 'delivery' ? '40.22' : '36.22',
    'labels' => '38.45',
    _ => switch (effScenario) {
      'delivery' => '44.80',
      'bar' => '34.00',
      'dine_in' => '62.50',
      _ => '38.45',
    },
  };
  final sampleSubtotal = switch (profile.docType) {
    'pack' => '228.97',
    'bill' => '81.85',
    'labels' => '35.93',
    _ => switch (effScenario) {
      'delivery' => '41.87',
      'bar' => '31.78',
      'dine_in' => '58.41',
      _ => '35.93',
    },
  };
  final samplePhone = switch (profile.docType) {
    'pack' => '(781) 555-0177',
    'ticket' => effScenario == 'takeout' ? '(781) 555-0122' : '(781) 555-0148',
    _ => '(781) 555-0148',
  };

  final ctx = <String, String>{
    'order_id': '0193f2a7-sample42',
    'short_id': 'sample42',
    'order_no': profile.docType == 'pack' ? '54' : (effScenario == 'delivery' ? '88' : '42'),
    'ticket_no': '3412',
    'table': effScenario == 'dine_in' || (profile.docType == 'bill' && effScenario != 'delivery') ? '12' : '',
    'guests': profile.docType == 'pack'
        ? '18'
        : (effScenario == 'dine_in' || (profile.docType == 'bill' && effScenario != 'delivery'))
        ? '4'
        : '',
    'customer': profile.docType == 'pack'
        ? 'Harbor Tech Office'
        : effScenario == 'delivery'
        ? 'Marcus Chen'
        : effScenario == 'bar'
        ? 'Sam Rivera'
        : 'Linda P.',
    'channel': profile.docType == 'pack'
        ? 'Catering'
        : effScenario == 'delivery'
        ? 'Phone'
        : effScenario == 'takeout'
        ? 'Online'
        : '',
    'server': effScenario == 'bar' ? 'Jordan' : 'Amy',
    'station': effScenario == 'bar' ? 'Bar' : (effScenario == 'takeout' ? 'Takeout' : 'Wok 1'),
    'total': sampleTotal,
    'subtotal': sampleSubtotal,
    'due': effScenario == 'paid' || effScenario == 'delivery'
        ? '0.00'
        : (profile.docType == 'bill' ? '16.22' : '38.45'),
    'date': '2026-12-02',
    'time': '18:42',
    'location': place.name,
    ...place.words,
    'address': sampleAddress,
    'address_url': encodedAddress,
    'maps_url': sampleAddress.isEmpty ? '' : 'https://maps.google.com/?q=$encodedAddress',
    'phone': samplePhone,
    'delivery_note': profile.docType == 'pack'
        ? 'Set up by reception before 11:45'
        : (effScenario == 'delivery' ? 'Ring side buzzer' : ''),
  };

  String interp(String tpl) => tpl.replaceAllMapped(RegExp(r'\{([a-z0-9_]+)\}'), (m) => ctx[m[1]] ?? m[0]!);

  PaperStep ln(String text, {String size = 'normal', bool bold = false, bool invert = false, String align = 'left'}) =>
      PaperStep(
        kind: 'line',
        text: text,
        bold: bold,
        big: size == 'large',
        center: align == 'center',
        invert: invert,
        size: size == 'normal' || size == 'large' ? null : size,
        align: align == 'right' ? 'right' : null,
      );

  PaperStep pair(String left, String right, {String size = 'normal', bool bold = false, bool invert = false}) =>
      PaperStep(
        kind: 'cols',
        text: left,
        right: right,
        bold: bold,
        big: size == 'large',
        invert: invert,
        size: size == 'normal' || size == 'large' ? null : size,
      );

  void addCustom(List<PaperStep> steps, LayoutElement el) {
    switch (el.kind) {
      case 'divider':
        steps.add(PaperStep(kind: 'rule', ruleStyle: el.style));
      case 'spacer':
        steps.add(PaperStep(kind: 'feed', count: el.lines));
      case 'custom_text':
        final rendered = interp(el.text);
        if (rendered.trim().isEmpty) return;
        for (final line in rendered.split('\n')) {
          steps.add(ln(line, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        }
      case 'barcode_2d':
        if (el.usesDeliveryAddress && sampleAddress.isEmpty) return;
        // (a placeholder of several lines, the hours, goes into a barcode on one line, as on the hub)
        String oneLine(String text) =>
            text.split('\n').map((part) => part.trim()).where((part) => part.isNotEmpty).join(', ');
        final resolved = oneLine(interp(el.data));
        final data = resolved.isEmpty ? '0193f2a7-sample42' : resolved;
        final cached = cachedBarcodes['${el.symbology}:${el.size}:${el.align}:$data'];
        steps.add(cached ?? fallbackBarcodeStep(el, data));
        final cap = oneLine(interp(el.caption));
        if (cap.isNotEmpty) steps.add(ln(cap, size: 'small', align: el.align));
      case 'logo':
        final logo = logosById[el.logoId] ?? logos.firstOrNull;
        if (logo != null && logo.width > 0 && logo.height > 0 && logo.bitsB64.isNotEmpty) {
          steps.add(
            PaperStep(
              kind: 'bitmap',
              gridWidth: logo.width,
              gridHeight: logo.height,
              bits: logo.bitsB64,
              graphicSize: el.size,
              align: el.align,
            ),
          );
        } else {
          steps.add(ln('[LOGO — choose or create an image]', size: 'small', bold: true, align: el.align));
        }
      case 'tip_guide':
        final base = double.tryParse(el.tipBase == 'after_tax' ? sampleTotal : sampleSubtotal) ?? 36.22;
        if (el.percents.isNotEmpty && base > 0) {
          steps.add(ln('Suggested tip', size: el.size, bold: true, align: el.align));
          steps.add(
            ln(
              [for (final p in el.percents) '$p%: \$${(base * p / 100).toStringAsFixed(2)}'].join('   '),
              size: el.size,
              align: el.align,
            ),
          );
        }
        if (el.tipLine) {
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(pair('Tip:', '________________', size: el.size));
          steps.add(pair('Total:', '________________', size: el.size, bold: true));
        }
        if (el.signatureLine) {
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(pair('Sign:', '________________________', size: el.size));
        }
    }
  }

  List<PaperStep> startPage() => [if (cols != 48) PaperStep(kind: 'paper', columns: cols)];

  void emitElements(
    List<PaperStep> out,
    List<LayoutElement> elements,
    void Function(List<PaperStep> steps, LayoutElement el, {required bool inGrid}) emitOne, {
    bool inContainer = false,
  }) {
    for (final el in elements) {
      if (!el.enabled) continue;
      if (el.isGrid) {
        final cells = <PaperGridCell>[];
        for (final cell in el.cells) {
          final cellSteps = <PaperStep>[];
          emitElements(cellSteps, cell.elements, emitOne, inContainer: true);
          if (cellSteps.isEmpty && el.collapseEmpty) continue;
          cells.add(PaperGridCell(flex: cell.flex, invert: cell.invert, steps: cellSteps));
        }
        if (cells.any((c) => c.steps.isNotEmpty)) {
          out.add(
            PaperStep(
              kind: 'grid',
              border: el.border,
              valign: el.valign,
              gap: el.gap,
              padding: el.padding,
              cells: cells,
            ),
          );
        }
      } else if (el.isBox) {
        final boxSteps = <PaperStep>[];
        emitElements(boxSteps, el.elements, emitOne, inContainer: true);
        if (boxSteps.isNotEmpty || !el.collapseEmpty) {
          out.add(
            PaperStep(
              kind: 'box',
              ruleStyle: el.style,
              margin: el.margin,
              padding: el.padding,
              invert: el.invert,
              steps: boxSteps.isEmpty ? const [PaperStep(kind: 'line', text: '')] : boxSteps,
            ),
          );
        }
      } else {
        emitOne(out, el, inGrid: inContainer);
      }
    }
  }

  if (profile.docType == 'labels') {
    List<PaperStep> oneLabel(int bag, String bagTitle) {
      final page = startPage();
      emitElements(page, profile.elements, (s, el, {required inGrid}) {
        if (!el.isField) {
          addCustom(s, el);
          return;
        }
        switch (el.field) {
          case 'order_number':
            s.add(ln('#42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'customer_name':
            s.add(ln('LINDA P.', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'order_customer':
            s.add(ln('#42  LINDA P.', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'bag_index':
            s.add(ln('BAG $bag OF 2', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'bag_name':
            s.add(ln(bagTitle, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'delivery_badge':
            s.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'delivery_address':
            s.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          case 'customer_phone':
            final ph = el.options['show_label'] != false ? 'Phone (781) 555-0148' : '(781) 555-0148';
            s.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'promised_time':
            s.add(ln('READY BY 19:05', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'order_id_stamp':
            s.add(ln('sample42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'print_timestamp':
            s.add(ln('2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'footer_stamp':
            s.add(
              ln('sample42  2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
        }
      });
      return page;
    }

    return [oneLabel(1, 'HOT FOOD'), oneLabel(2, 'SUSHI & COLD')];
  }

  void emitDocElement(List<PaperStep> steps, LayoutElement el, {required bool inGrid}) {
    if (!el.isField) {
      addCustom(steps, el);
      return;
    }
    if (profile.docType == 'ticket') {
      final tno = effScenario == 'takeout'
          ? 148
          : effScenario == 'delivery'
          ? 149
          : effScenario == 'bar'
          ? 150
          : 3412;
      final kind = effScenario == 'delivery'
          ? 'delivery'
          : effScenario == 'takeout'
          ? 'takeout'
          : 'dine in';
      switch (el.field) {
        case 'station_header':
          final st = effScenario == 'bar' ? 'BAR' : (effScenario == 'takeout' ? 'TAKEOUT' : 'WOK 1');
          steps.add(ln(st, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_number':
          steps.add(ln('#$tno', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_type':
          steps.add(ln(kind, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_time':
          steps.add(ln('18:42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_meta':
          steps.add(pair('#$tno  $kind', '18:42', size: el.size, bold: el.bold, invert: el.invert));
        case 'order_number':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            final ono = effScenario == 'delivery' ? '#88' : '#42';
            steps.add(ln(ono, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'customer_name':
          if (effScenario == 'bar') {
            steps.add(ln('TAB SAM RIVERA', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout' || effScenario == 'delivery') {
            final cname = effScenario == 'delivery' ? 'MARCUS CHEN' : 'LINDA P.';
            steps.add(ln(cname, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'order_banner':
          if (effScenario == 'bar') {
            steps.add(ln('TAB SAM RIVERA', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout' || effScenario == 'delivery') {
            final who = effScenario == 'delivery' ? '#88  MARCUS CHEN' : '#42  LINDA P.';
            steps.add(ln(who, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'promised_time':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            steps.add(ln('READY BY 19:05', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'payment_status':
          final hi = el.options['highlight_unpaid'] != false;
          if (effScenario == 'takeout') {
            final effInv = el.invert || hi;
            final effAl = (hi && el.align == 'left') ? 'center' : el.align;
            steps.add(ln('NOT PAID  \$38.45', size: el.size, bold: el.bold, invert: effInv, align: effAl));
          } else if (effScenario == 'delivery') {
            steps.add(ln('PAID', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'table_name':
          if (effScenario == 'dine_in') {
            steps.add(ln('Table 12', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'guest_count':
          if (effScenario == 'dine_in') {
            steps.add(ln('4 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'channel':
          if (effScenario == 'delivery') {
            steps.add(ln('Phone  DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout') {
            steps.add(ln('Online', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'table_channel':
          if (effScenario == 'dine_in') {
            steps.add(ln('Table 12  4 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'delivery') {
            steps.add(ln('Phone  DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout') {
            steps.add(ln('Online', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_address':
          if (effScenario == 'delivery') {
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          }
        case 'customer_phone':
          if (effScenario == 'delivery' || effScenario == 'takeout') {
            final rawPh = effScenario == 'takeout' ? '(781) 555-0122' : '(781) 555-0148';
            final ph = el.options['show_label'] != false ? 'Phone $rawPh' : rawPh;
            steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_note':
          if (effScenario == 'delivery') {
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'server':
          final srv = effScenario == 'bar' ? 'Jordan' : 'Amy';
          steps.add(ln('Server $srv', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'course':
          if (effScenario == 'dine_in') {
            steps.add(ln('Course: Entrees', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'ticket_part':
          steps.add(ln('Ticket 1 of 2', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'also_at':
          final others = switch (effScenario) {
            'takeout' => 'Wok 1, Sushi Bar',
            'delivery' => 'Fryer',
            'bar' => 'Kitchen',
            _ => 'Sushi Bar',
          };
          steps.add(ln('Also at: $others', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'top_rule' || 'bottom_rule':
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'allergies':
          final told = switch (effScenario) {
            'takeout' => 'Order: Peanuts',
            'delivery' => 'Order: Sesame',
            'bar' => 'Tab: Citrus',
            _ => 'Seat 1: Peanuts',
          };
          final toldAl = el.align == 'center' ? 'left' : el.align;
          steps.add(ln('ALLERGY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln(told, bold: el.bold, align: toldAl));
          steps.add(const PaperStep(kind: 'rule'));
        case 'customer_note':
          final note = switch (effScenario) {
            'takeout' => 'Please pack extra soy sauce on the side',
            'delivery' => 'Ring side buzzer, leave on porch',
            'bar' => 'Coaster on the side',
            _ => 'Celebrating anniversary',
          };
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(ln(note, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(const PaperStep(kind: 'rule'));
        case 'dishes':
          final showSeats = el.options['show_seats'] != false;
          final showMods = el.options['show_modifiers'] != false;
          final showNotes = el.options['show_notes'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          final bagged = effScenario == 'takeout' || effScenario == 'delivery';
          String tag(int n) => !showSeats ? '' : (bagged ? ' [BAG $n]' : ' [s$n]');
          if (effScenario == 'bar') {
            steps.add(
              ln('2 x Lychee Martini${tag(1)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + Up', size: modSz, invert: el.invert, align: el.align));
            steps.add(
              ln('1 x Sapporo Draft (20oz)${tag(2)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showNotes) {
              steps.add(ln('    ** chilled glass **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else if (effScenario == 'takeout') {
            steps.add(
              ln(
                "1 x General Gao's Chicken (Qt)${tag(1)}",
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) {
              steps.add(ln('    + Brown rice', size: modSz, invert: el.invert, align: el.align));
              steps.add(ln('    + Extra spicy', size: modSz, invert: el.invert, align: el.align));
            }
            steps.add(
              ln('2 x Spicy Tuna Roll${tag(2)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + No sesame', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** cut in 8 **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else if (effScenario == 'delivery') {
            steps.add(
              ln('1 x Beef Lo Mein (Qt)${tag(1)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + Less oil', size: modSz, invert: el.invert, align: el.align));
            steps.add(
              ln('2 x Scallion Pancakes${tag(1)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + Extra ginger soy', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** extra crispy **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else {
            steps.add(ln('1 x 左宗鸡 (Qt)${tag(2)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
            if (showMods) {
              steps.add(ln('    + 加辣', size: modSz, invert: el.invert, align: el.align));
              steps.add(ln('    + 糙米', size: modSz, invert: el.invert, align: el.align));
            }
            steps.add(
              ln(
                '2 x Kung Pao Chicken (Pt)${tag(1)}',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) steps.add(ln('    + no peanuts', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** allergy: peanut **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          }
        case 'bag_items':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            steps.add(const PaperStep(kind: 'rule'));
            steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
            final items = effScenario == 'delivery'
                ? const ['3 x Chopsticks', 'Forks']
                : const ['2 x Chopsticks', 'Napkins'];
            for (final item in items) {
              steps.add(ln(item, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
            }
          }
        case 'order_id_stamp':
          steps.add(ln('sample42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln('2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(
            ln('sample42  2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
      }
    } else if (profile.docType == 'bill') {
      switch (el.field) {
        case 'restaurant_name':
          if (place.name.isNotEmpty) {
            steps.add(ln(place.name, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_address' || 'restaurant_hours':
          for (final text in el.field == 'restaurant_address' ? place.address : place.hours) {
            steps.add(ln(text, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_phone' || 'restaurant_fax':
          final (number, word) = el.field == 'restaurant_phone' ? (place.phone, 'Phone') : (place.fax, 'Fax');
          if (number.isNotEmpty) {
            final said = el.options['show_label'] == true ? '$word $number' : number;
            steps.add(ln(said, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_email' || 'restaurant_website':
          final text = el.field == 'restaurant_email' ? place.email : place.website;
          if (text.isNotEmpty) steps.add(ln(text, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        // (a hub older than the address and the phone number as fields of their own: one field held both)
        case 'restaurant_details':
          steps.add(
            ln('142 Harbor Ave · (781) 555-0199', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'header':
          steps.add(ln('Golden Dragon Kitchen', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('142 Harbor Ave · (781) 555-0199', align: el.align));
          steps.add(const PaperStep(kind: 'rule'));
        case 'table_order':
          final w = effScenario == 'delivery' ? 'Order #88' : 'Table 12';
          steps.add(ln(w, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'guests_customer':
          final d = effScenario == 'delivery' ? 'Marcus Chen' : '4 guests';
          steps.add(ln(d, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'check_time':
          steps.add(ln('6:42 PM', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_info':
          final left = effScenario == 'delivery' ? 'Order #88  Marcus Chen' : 'Table 12  4 guests';
          steps.add(pair(left, '6:42 PM', size: el.size, bold: el.bold, invert: el.invert));
        case 'channel':
          if (effScenario == 'delivery') {
            steps.add(ln('Phone', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'server':
          steps.add(ln('Server Amy', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'check_date':
          steps.add(ln('Dec 2, 2026', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'server_date':
          final who = effScenario == 'delivery' ? 'Phone  Server Amy' : 'Server Amy';
          steps.add(pair(who, 'Dec 2, 2026', size: el.size, bold: el.bold, invert: el.invert));
        case 'split_note':
          final note = effScenario == 'delivery' ? 'Check 1 of 1' : 'Check 1 of 2';
          steps.add(ln(note, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'delivery_banner':
          if (effScenario == 'delivery') {
            if (!inGrid && el.options['top_divider'] != false) {
              steps.add(const PaperStep(kind: 'rule'));
            }
            steps.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_address':
          if (effScenario == 'delivery') {
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          }
        case 'customer_phone':
          if (effScenario == 'delivery' || el.options['all_orders'] == true) {
            final ph = el.options['show_label'] != false ? 'Phone (781) 555-0148' : '(781) 555-0148';
            steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_note':
          if (effScenario == 'delivery') {
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_info':
          if (effScenario == 'delivery') {
            steps.add(const PaperStep(kind: 'rule'));
            steps.add(ln('DELIVERY', size: 'large', bold: true, invert: el.invert, align: el.align));
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            steps.add(ln('Phone (781) 555-0148', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'header_rule' || 'items_rule' || 'totals_rule' || 'total_rule':
          // (nothing over the first rule to set off, where the restaurant says nothing of itself)
          if (el.field == 'header_rule' && place.isEmpty) break;
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'items':
          final showMods = el.options['show_modifiers'] != false;
          final showDisc = el.options['show_discounts'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          steps.add(pair("1  General Gao's Chicken (Qt)", '25.95', size: el.size, bold: el.bold, invert: el.invert));
          if (showMods) steps.add(ln('   Brown rice +1.00', size: modSz, invert: el.invert));
          steps.add(pair('2  Hot & Sour Soup', '7.90', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('1  Peking Duck', '48.00', size: el.size, bold: el.bold, invert: el.invert));
          if (showDisc) steps.add(ln('   Manager comp -48.00', size: modSz, invert: el.invert));
        case 'subtotal':
          steps.add(pair('Subtotal', '81.85', size: el.size, bold: el.bold, invert: el.invert));
        case 'discounts':
          steps.add(pair('Manager comp, Peking Duck', '-48.00', size: el.size, bold: el.bold, invert: el.invert));
        case 'service_charges':
          if (effScenario == 'delivery') {
            steps.add(pair('Delivery fee', '4.00', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'tax':
          steps.add(pair('Sales tax 7%', '2.37', size: el.size, bold: el.bold, invert: el.invert));
        case 'subtotal_tax':
          steps.add(pair('Subtotal', '81.85', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('Manager comp, Peking Duck', '-48.00', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('Sales tax 7%', '2.37', size: el.size, bold: el.bold, invert: el.invert));
        case 'total':
          final tot = effScenario == 'delivery' ? '\$40.22' : '\$36.22';
          steps.add(pair('TOTAL', tot, size: el.size, bold: el.bold, invert: el.invert));
        case 'payments':
          if (effScenario == 'paid' || effScenario == 'delivery') {
            final label = effScenario == 'delivery' ? 'Paid online' : 'Paid card';
            final amt = effScenario == 'delivery' ? '-40.22' : '-36.22';
            steps.add(pair(label, amt, size: el.size, bold: el.bold, invert: el.invert));
          } else {
            steps.add(pair('Paid cash', '-20.00', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'amount_due':
          if (effScenario == 'paid' || effScenario == 'delivery') {
            steps.add(ln('PAID IN FULL', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else {
            steps.add(pair('DUE', '\$16.22', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'payments_due':
          final paidRowSz = el.size == 'large' ? 'normal' : el.size;
          if (effScenario == 'paid' || effScenario == 'delivery') {
            final label = effScenario == 'delivery' ? 'Paid online' : 'Paid card';
            steps.add(pair(label, '-36.22', size: paidRowSz, invert: el.invert));
            steps.add(ln('PAID IN FULL', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else {
            steps.add(pair('Paid cash', '-20.00', size: paidRowSz, invert: el.invert));
            steps.add(pair('DUE', '\$16.22', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'loyalty_points':
          steps.add(const PaperStep(kind: 'rule'));
          steps.add(
            ln(
              'You earned 36 points today · Balance: 240 pts',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'footer':
          steps.add(const PaperStep(kind: 'rule'));
          steps.add(ln('Thank you!', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_id_stamp':
          steps.add(ln('sample42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln('2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(
            ln('sample42  2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
      }
    } else if (profile.docType == 'pack') {
      final sigUnderscores = inGrid ? '____________' : '______________________________';
      switch (el.field) {
        case 'pack_header':
          steps.add(ln('PACK SHEET', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_number':
          steps.add(ln('#54', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_name':
          steps.add(ln('HARBOR TECH OFFICE', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_banner':
          steps.add(ln('#54  HARBOR TECH OFFICE', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'promised_time':
          steps.add(ln('FOR 12:00  SAT DEC 5', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'handover_mode':
          steps.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'delivery_address':
          steps.add(
            ln(
              '500 Atlantic Ave, Floor 4, Boston, MA 02210',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'promised_handover':
          steps.add(ln('FOR 12:00  SAT DEC 5', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('DELIVERY', size: 'large', bold: true, invert: el.invert, align: el.align));
          steps.add(
            ln(
              '500 Atlantic Ave, Floor 4, Boston, MA 02210',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'channel':
          steps.add(ln('Catering', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'guest_count':
          steps.add(ln('18 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_phone':
          final ph = el.options['show_label'] == true ? 'Phone (781) 555-0177' : '(781) 555-0177';
          steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'contact_guests':
          steps.add(
            ln('Catering  18 guests  (781) 555-0177', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'event_note':
          steps.add(
            ln(
              '** Set up by reception before 11:45 **',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'customer_note':
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(
            ln('Call upon arrival at reception', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'notes':
          steps.add(
            ln(
              '** Set up by reception before 11:45 **',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(
            ln('Call upon arrival at reception', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'payment_status':
          steps.add(ln('PAID', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'top_rule' || 'dishes_rule' || 'summary_rule' || 'bottom_rule':
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'allergies':
          final toldAl = el.align == 'center' ? 'left' : el.align;
          steps.add(ln('ALLERGY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('Bag 2: Tree nuts', bold: el.bold, align: toldAl));
          steps.add(const PaperStep(kind: 'rule'));
        case 'dishes':
          final showSeats = el.options['show_seats'] != false;
          final showMods = el.options['show_modifiers'] != false;
          final showNotes = el.options['show_notes'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          String ptag(int n) => showSeats ? ' [s$n]' : '';
          steps.add(
            ln(
              '[ ] 2 x House Lo Mein Tray${ptag(1)}',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          if (showMods) steps.add(ln('        + Vegetable', size: modSz, invert: el.invert, align: el.align));
          steps.add(
            ln(
              "[ ] 1 x General Gao's Chicken Tray${ptag(1)}",
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          if (showMods) steps.add(ln('        + Sauce on side', size: modSz, invert: el.invert, align: el.align));
          if (showNotes) {
            steps.add(
              ln('        ** extra serving spoon **', size: modSz, bold: true, invert: el.invert, align: el.align),
            );
          }
          steps.add(
            ln(
              '[ ] 2 x Cucumber Salad Tray${ptag(2)}',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'dish_count':
          steps.add(ln('3 dishes to pack', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'bag_items':
          steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
          steps.add(ln('20 x Plates & Napkins', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'bag_summary':
          steps.add(ln('3 dishes to pack', bold: true, invert: el.invert, align: el.align));
          steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
          steps.add(ln('20 x Plates & Napkins', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(const PaperStep(kind: 'rule'));
        case 'packed_by':
          if (!inGrid) steps.add(const PaperStep(kind: 'feed'));
          steps.add(ln('Packed by  $sigUnderscores', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'checked_by':
          if (!inGrid) steps.add(const PaperStep(kind: 'feed'));
          steps.add(ln('Checked by $sigUnderscores', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'signatures':
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(
            ln(
              'Packed by  ______________________________',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(
            ln(
              'Checked by ______________________________',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(const PaperStep(kind: 'rule'));
        case 'order_id_stamp':
          steps.add(ln('sample42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln('2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(
            ln('sample42  2026-12-02 18:42:00', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
      }
    }
  }

  final pageSteps = startPage();
  emitElements(pageSteps, profile.elements, emitDocElement);
  return [pageSteps];
}

List<int> _glyph5x7(String ch) => switch (ch) {
  'A' => const [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
  'B' => const [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
  'C' => const [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
  'D' => const [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
  'E' => const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
  'F' => const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
  'G' => const [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
  'H' => const [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
  'I' => const [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
  'J' => const [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C],
  'K' => const [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
  'L' => const [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
  'M' => const [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
  'N' => const [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
  'O' => const [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
  'P' => const [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
  'Q' => const [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
  'R' => const [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
  'S' => const [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
  'T' => const [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
  'U' => const [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
  'V' => const [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
  'W' => const [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11],
  'X' => const [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
  'Y' => const [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
  'Z' => const [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
  '0' => const [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
  '1' => const [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
  '2' => const [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
  '3' => const [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E],
  '4' => const [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
  '5' => const [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
  '6' => const [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
  '7' => const [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
  '8' => const [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
  '9' => const [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
  '&' => const [0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D],
  '-' => const [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
  '+' => const [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00],
  ' ' => const [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
  _ => const [0x0E, 0x11, 0x02, 0x04, 0x04, 0x00, 0x04],
};
