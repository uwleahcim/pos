part of '../print_layouts_screen.dart';

/// What opens under a row that is being worked on: everything that can be set for one element, by its
/// kind (a field's size and options, a barcode's data, a logo, a text, a tip guide, a rule, a gap).
mixin _PrintLayoutsInspector on _PrintLayoutsCore, _PrintLayoutsChanges, _PrintLayoutsAdding, _PrintLayoutsRestaurant {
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
              // (a hub from before a dish had a ticket name in each language sends neither switch)
              for (final MapEntry(key: language, value: label) in dishLanguageLabels.entries)
                if (el.options.containsKey(language))
                  FilterChip(
                    key: ValueKey('opt:${el.id}:$language'),
                    label: Text(label),
                    selected: el.options[language] != false,
                    onSelected: (on) =>
                        _updateElement(el.id, (c) => c.copyWith(options: withDishLanguage(c.options, language, on))),
                  ),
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
          // How a field that prints both names of a dish arranges them (a hub from before it could sends
          // neither choice). While the field prints one language they stand greyed where they are, each on
          // the side it was left on: a tap on a language above moves nothing under it.
          if (dishArrangementLabels.keys.any(el.options.containsKey)) ...[
            const SizedBox(height: 10),
            Text('Both names', style: theme.textTheme.labelLarge),
            for (final MapEntry(key: option, value: (off, on)) in dishArrangementLabels.entries)
              if (el.options.containsKey(option))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (chosen, label) in [(false, off), (true, on)])
                        ChoiceChip(
                          key: ValueKey('opt:${el.id}:$option:$chosen'),
                          label: Text(label),
                          selected: (el.options[option] == true) == chosen,
                          onSelected: dishLanguage(el.options) != null
                              ? null
                              : (_) =>
                                    _updateElement(el.id, (c) => c.copyWith(options: {...c.options, option: chosen})),
                        ),
                    ],
                  ),
                ),
          ],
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
            decoration: InputDecoration(
              labelText: 'Barcode URL or content',
              hintText: '{maps_url} or https://pay.example/{order_id}?due={due}',
              border: const OutlineInputBorder(),
              isDense: true,
              errorText: el.dataTooLong,
              errorMaxLines: 3,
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
          Text('Round the total up', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (step, words) in const [(1, 'Next \$1'), (5, 'Next \$5'), (10, 'Next \$10')])
                FilterChip(
                  key: ValueKey('tip-round:${el.id}:$step'),
                  label: Text(words),
                  selected: el.roundUps.contains(step),
                  onSelected: (on) {
                    final next = [
                      for (final s in const [1, 5, 10])
                        if (s == step ? on : el.roundUps.contains(s)) s,
                    ];
                    _updateElement(el.id, (c) => c.copyWith(roundUps: next));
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
}
