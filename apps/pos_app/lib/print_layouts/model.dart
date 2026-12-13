/// What a paper layout is (part of `print_layouts.dart`): the words the editor shows for each choice, what
/// the hub says a paper can carry ([LayoutCatalog]), a logo, an element and a row of them, when a profile
/// applies ([ProfileMatch]), the profile with everything the editor does to one ([LayoutProfile]), and the
/// whole setting as the hub gives it ([PrintLayoutsSettings]).
///
/// Nothing here draws a paper or knows of a step of one: that is `preview.dart`, which reads this
/// (test/print_layouts_parts_test.dart).
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../print_sizes.dart';
import '../printers.dart';
import '../restaurant.dart';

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

/// How many bytes of UTF-8 a 2D barcode of each kind holds, and how many codewords a Data Matrix has for
/// them: what the hub's encoders make (backend/src/pos/printing/barcodes.py).
const codeBytes = {'qr': 270, 'pdf417': 240, 'datamatrix': 140};
const dataMatrixCodewords = 144;

/// Null where a 2D barcode of this kind holds all of [data]. Otherwise how much there is and how much the
/// kind holds, in words for whoever edits the layout.
///
/// The hub makes no code of a part of its data: it leaves the code and its caption off the paper (`too_much`
/// in backend/src/pos/printing/barcodes.py), and refuses a layout whose typed data is too long before any
/// placeholder is filled in. This is a second copy of that rule, so that the paper the editor draws by itself
/// leaves the same code off. The hub's worked examples hold it to the hub's (`codes` in
/// backend/tests/contract/golden.json, test/golden_contract_test.dart).
String? codeTooLong(String symbology, String data) {
  final kind = codeBytes.containsKey(symbology) ? symbology : 'qr'; // a kind there is not is drawn as a QR code
  final said = data.trim();
  final bytes = utf8.encode(said.isEmpty ? ' ' : said);
  final most = codeBytes[kind]!;
  final label = symbologyLabels[kind]!;
  if (bytes.length > most) return '${bytes.length} bytes, and a $label holds $most';
  if (kind != 'datamatrix') return null;
  // A Data Matrix has codewords: two figures side by side take one, a plain letter one, and each byte of any
  // other letter two.
  bool figure(int at) => at < bytes.length && bytes[at] >= 48 && bytes[at] <= 57;
  var words = 0;
  for (var at = 0; at < bytes.length; at++) {
    if (figure(at) && figure(at + 1)) {
      at++;
      words++;
    } else {
      words += bytes[at] < 128 ? 1 : 2;
    }
  }
  if (words <= dataMatrixCodewords) return null;
  return '${bytes.length} bytes that take $words of its codewords, and a $label holds $dataMatrixCodewords';
}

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

/// The two switches of a Dishes field for the languages a paper names its dishes in, and what each says: a
/// dish has a name for its ticket in each (the menu editor's two boxes; pos.menu.kitchen_names on the hub).
/// Both on is both names on a line, the Chinese first, as a ticket always printed them.
const dishLanguageLabels = {'show_english': 'Show English names', 'show_chinese': 'Show Chinese names'};

/// The options of a Dishes field with the switch of one language ([language], a key of
/// [dishLanguageLabels]) turned [on] or off. A paper never names a dish in no language: turning off the
/// only one that is on turns the other on, so the tap changes the paper from one language to the other.
Map<String, dynamic> withDishLanguage(Map<String, dynamic> options, String language, bool on) {
  final out = {...options, language: on};
  if (dishLanguageLabels.keys.every((key) => out[key] == false)) {
    for (final key in dishLanguageLabels.keys) {
      out[key] = key != language;
    }
  }
  return out;
}

/// The one language a Dishes field with these options names its dishes in, `en` or `zh`; null is both, which
/// neither switch on is too (the hub keeps no layout that way).
String? dishLanguage(Map<String, dynamic> options) {
  final english = options['show_english'] != false, chinese = options['show_chinese'] != false;
  return english == chinese ? null : (english ? 'en' : 'zh');
}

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
    this.roundUps = const [],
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
      roundUps: [
        for (final s in json['round_ups'] as List? ?? const [])
          if (s is num) s.toInt(),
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

  /// A tip guide's round-ups: 1, 5 or 10, each a tip that takes the total up to the next whole dollar, $5
  /// or $10 (always the total with tax, whatever [tipBase] is), smallest first.
  final List<int> roundUps;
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

  /// What the editor says under the data of a 2D barcode whose typed words are too long by themselves, before
  /// any placeholder is filled in: no paper would have the code, and the hub does not save such a layout.
  /// Null where they fit.
  String? get dataTooLong {
    final over = codeTooLong(symbology, data.replaceAll(RegExp(r'\{[a-z0-9_]+\}'), ''));
    return over == null ? null : 'Too long before any placeholder is filled in: $over.';
  }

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
    List<int>? roundUps,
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
    roundUps: roundUps ?? this.roundUps,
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
      'round_ups': roundUps,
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
