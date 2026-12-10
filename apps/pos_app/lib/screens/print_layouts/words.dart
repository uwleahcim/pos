part of '../print_layouts_screen.dart';

/// What a row of the editor says of its element: its name, the line under it, and its icon.
mixin _PrintLayoutsWords on _PrintLayoutsCore {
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
      final ups = [for (final s in el.roundUps) 'up to \$$s'];
      final pcts = el.percents.isEmpty && ups.isEmpty
          ? 'Blank tip lines'
          : [...el.percents.map((p) => '$p%'), ...ups].join(' / ');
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
}
