part of '../menu_editor.dart';

/// An option group (choice of rice, spice level): its rules, the stations whose tickets list what is picked
/// in it, and its options with their prices.
class GroupEditor extends StatelessWidget {
  const GroupEditor({
    super.key,
    required this.catalog,
    required this.groupKey,
    required this.onChanged,
    this.stations,
    this.waits = const {},
  });

  final MenuCatalog catalog;
  final String groupKey;
  final VoidCallback onChanged;

  /// The stations as the hub lists them, with the printer serving each; null when the hub did not say.
  final StationList? stations;

  /// What waits for its day of what the options add, by option ("addons:shrimp"), as the hub listed it when
  /// the menu was read and since on "Start on a day" (docs/prices-ahead.md). An option among them says so
  /// under its row.
  final Map<String, WaitingFor> waits;

  @override
  Widget build(BuildContext context) {
    final group = catalog.get('group', groupKey)!;
    final options = catalog.optionsOf(groupKey);
    final source = group['source_category'] as String?;
    final sourceCategory = source == null ? null : catalog.get('category', source);
    final usedBy = catalog
        .all('attachment')
        .where((a) => a['group'] == groupKey)
        .map((a) => nameOf(catalog.get(a['owner_kind'] == 'item' ? 'item' : 'category', a['owner'] as String)))
        .toList();
    int? whole(String t) => t.trim().isEmpty ? null : int.tryParse(t.trim());
    final rules = ReportCard(
      key: const ValueKey('part:rules'),
      head: 14,
      children: [
        _names(group, onChanged),
        const SizedBox(height: 12),
        // (three to a line in a card on a tablet, two on a phone, where three would cut their names short)
        _Boxes(
          least: const [150, 150, 150, 150],
          children: [
            _text('$groupKey/min', 'Pick at least', '${group['min_select'] ?? 0}', (t) {
              group['min_select'] = whole(t) ?? 0;
              onChanged();
            }, number: true),
            _text('$groupKey/max', 'Pick at most', '${group['max_select'] ?? ''}', (t) {
              group['max_select'] = whole(t);
              onChanged();
            }, number: true),
            _text('$groupKey/free', 'Free picks', '${group['free_count'] ?? 0}', (t) {
              group['free_count'] = whole(t) ?? 0;
              onChanged();
            }, number: true),
          ],
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          key: ValueKey('$groupKey/quantity'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Several of the same option'),
          subtitle: const Text(
            'An option can go on a dish more than once (2x Chicken fingers on a platter). '
            'Each one counts toward the picks and is charged.',
          ),
          value: group['allow_quantity'] == true,
          onChanged: (v) {
            group['allow_quantity'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        _Boxes(
          least: const [_half, _half],
          children: [
            _dropdown<String?>(
              label: 'Options come from',
              width: null,
              value: source,
              items: {
                null: 'Options typed here',
                for (final c in catalog.categories()) c['code'] as String: 'The dishes of ${nameOf(c)}',
              },
              onChanged: (v) {
                group['source_category'] = v;
                syncSourcedOptions(catalog, groupKey);
                onChanged();
              },
            ),
          ],
        ),
        if (sourceCategory != null)
          _note(
            context,
            'Every dish on sale in ${nameOf(sourceCategory)} is an option here, kept in step with the category '
            'each time the menu is saved. Options added by hand stay beside them.',
          ),
      ],
    );
    final tickets = !hubHidesGroups(catalog)
        ? null
        : ReportCard(
            key: const ValueKey('part:tickets'),
            children: [
              const ReportHeading('On the tickets at'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in catalog.stations())
                    FilterChip(
                      key: ValueKey('$groupKey/ticket:${s['code']}'),
                      label: Text(nameOf(s)),
                      // lit: this station's ticket lists the group
                      selected: !hiddenAt(group).contains(s['code']),
                      onSelected: (shown) {
                        showOnTickets(catalog, groupKey, s['code'] as String, shown);
                        onChanged();
                      },
                    ),
                ],
              ),
              _note(context, ticketsLine(catalog, groupKey), key: ValueKey('$groupKey/tickets-line')),
            ],
          );
    final words = !catalog.pricesWords
        ? null
        : ReportCard(
            key: const ValueKey('part:words'),
            children: [
              ReportHeading(pricedWords.values.join(', ')),
              for (final word in pricedWords.keys)
                _FactorChips(
                  id: groupKey,
                  word: word,
                  value: catalog.groupFactor(groupKey, word),
                  location: catalog.locationFactor(word),
                  onPicked: (factor) {
                    catalog.setGroupFactor(groupKey, word, factor);
                    onChanged();
                  },
                ),
              _note(
                context,
                'On a choice picked here: ${wordsLine(catalog, groupKey)} $_wordsSmallPrint',
                key: ValueKey('$groupKey/words-line'),
                top: 0,
              ),
            ],
          );
    final optionsCard = ReportCard(
      key: const ValueKey('part:options'),
      foot: 4,
      children: [
        const ReportHeading('Options'),
        const SizedBox(height: 6),
        for (final o in options) ...[
          Padding(
            // (an option of which something waits has that said close under its row, and the room after it)
            padding: EdgeInsets.only(bottom: waits.containsKey(o['id']) ? 6 : 14),
            // One line where the page is wide enough for it. Where it is not (a tablet), what does not fit
            // goes on a line under it, close to its own option: nothing runs off the edge of the page.
            child: Wrap(
              key: ValueKey('${o['id']}/row'),
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (o['linked_variant'] != null)
                  // a choice that is a dish is called what the dish is called; a rename follows
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 352),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: sourceCategory != null ? 'Dish of ${nameOf(sourceCategory)}' : 'Dish',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      child: Text(
                        optionName(catalog, o),
                        key: ValueKey('${o['id']}/dish'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                else
                  // (352 across where the card has that, and the card's width on a phone that has less: the
                  // two boxes share what there is and neither runs past the edge)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 352),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 200,
                          child: _text('${o['id']}/en', 'Option', nameOf(o), (t) => _setName(o, 'en', t)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 140,
                          child: _text('${o['id']}/zh', '中文', (o['names'] as Map?)?['zh'] as String? ?? '', (t) {
                            _setName(o, 'zh', t);
                          }),
                        ),
                      ],
                    ),
                  ),
                SizedBox(
                  width: 110,
                  child: _price(
                    '${o['id']}/price',
                    o,
                    'price',
                    saved: catalog.saved('option', o['id'] as String),
                    onChanged: onChanged,
                    label: 'Adds',
                  ),
                ),
                // what one portion of it costs to make, beside what it adds to the price (docs/cost-per-dish.md,
                // "What an option costs"); a hub from before it kept one refuses the field, and gets no box
                if (catalog.keepsOptionCosts)
                  SizedBox(
                    width: 124,
                    child: _optionCost(
                      '${o['id']}',
                      o,
                      saved: catalog.saved('option', o['id'] as String),
                      onChanged: onChanged,
                    ),
                  ),
                // lit: a dish comes with this option unless somebody picks otherwise
                FilterChip(
                  key: ValueKey('${o['id']}/default'),
                  label: const Text('Default'),
                  selected: o['is_default'] == true,
                  onSelected: (v) {
                    o['is_default'] = v;
                    onChanged();
                  },
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('On sale'),
                    Switch(
                      value: o['active'] != false,
                      onChanged: (v) {
                        o['active'] = v;
                        onChanged();
                      },
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: ValueKey('${o['id']}/routes'),
                      tooltip: o['routes_to'] == null
                          ? 'Also print the dish at another station (take out, say)'
                          : 'Also prints the dish at ${_stationName(catalog, o['routes_to'] as String?)}',
                      icon: Icon(
                        o['routes_to'] == null ? Icons.print_outlined : Icons.print,
                        color: o['routes_to'] == null ? null : Theme.of(context).colorScheme.primary,
                      ),
                      onPressed: () async {
                        final picked = await showDialog<String>(
                          context: context,
                          builder: (_) => _RouteDialog(
                            option: optionName(catalog, o),
                            current: o['routes_to'] as String?,
                            stations: catalog.stations(),
                            served: stations,
                          ),
                        );
                        if (picked == null) return;
                        o['routes_to'] = picked == _nowhere ? null : picked;
                        onChanged();
                      },
                    ),
                    if (o['linked_variant'] == null)
                      IconButton(
                        key: ValueKey('${o['id']}/link'),
                        tooltip: 'Make this option a dish from the menu',
                        icon: const Icon(Icons.link),
                        onPressed: () async {
                          final variant = await showDialog<String>(
                            context: context,
                            builder: (_) => _SearchPickDialog(title: 'Which dish?', options: dishChoices(catalog)),
                          );
                          if (variant == null) return;
                          o['linked_variant'] = variant;
                          o['names'] = <String, dynamic>{}; // called what the dish is called
                          o['kitchen_label'] = null;
                          onChanged();
                        },
                      )
                    else if (sourceCategory == null || o['linked_variant'] == null)
                      IconButton(
                        key: ValueKey('${o['id']}/unlink'),
                        tooltip: 'Make this option a word again',
                        icon: const Icon(Icons.link_off),
                        onPressed: () {
                          o['names'] = {'en': optionName(catalog, o)};
                          o['linked_variant'] = null;
                          onChanged();
                        },
                      ),
                    // a dish the category put here comes back on save: only its own options can go
                    if (sourceCategory == null || o['linked_variant'] == null)
                      IconButton(
                        tooltip: 'Remove this option',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          catalog.delete('option', o['id'] as String);
                          onChanged();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          // What it adds from a day on, where a new amount waits for that day (docs/prices-ahead.md, "What
          // waits, where a price is typed"): known as the page is drawn, and no typing changes it.
          if (waits[o['id']] case final waiting?)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _left(waitsLine(context, waiting, key: ValueKey('${o['id']}/waits'))),
            ),
        ],
        if (catalog.keepsOptionCosts)
          _note(
            context,
            'Costs you is what one portion of the option adds to what a dish costs you to make: the extra '
            'shrimp. It is counted each time the option goes out on a dish, also where the dish comes with '
            'it, twice for Extra and not for No. Leave it empty where the option is already in the dish\'s own '
            'cost, or where you do not know. Only this editor and a manager\'s reports show it.',
            key: const ValueKey('option-costs-note'),
            top: 0,
          ),
        _left(
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add an option'),
            onPressed: () {
              final code = _uniqueCode(catalog, 'option', 'opt', prefix: '$groupKey:');
              catalog.put('option', {
                'id': '$groupKey:$code',
                'group': groupKey,
                'code': code,
                'names': {'en': 'New option'},
                'kitchen_label': null,
                'price_mode': 'delta',
                'price': '0.00',
                'is_default': false,
                'max_qty': null,
                'effects': <dynamic>[],
                'linked_variant': null,
                'child_groups': <String>[],
                'station': null,
                'routes_to': null,
                'sort': options.length,
                'active': true,
                if (catalog.keepsOptionCosts) 'cost': null,
              });
              onChanged();
            },
          ),
        ),
      ],
    );
    return EditorParts(
      lead: [_Title(nameOf(group), under: usedBy.isEmpty ? '' : 'Asked for by ${usedBy.join(', ')}')],
      first: [rules],
      second: [?tickets, ?words],
      // its options are the widest thing an editor has: they close the page across both columns
      foot: [optionsCard],
      across: true,
    );
  }

  void _setName(Map<String, dynamic> row, String locale, String text) {
    final names = Map<String, dynamic>.from(row['names'] as Map? ?? const {});
    if (text.trim().isEmpty) {
      names.remove(locale);
    } else {
      names[locale] = text.trim();
    }
    row['names'] = names;
    // the kitchen reads the option's label; keep it with the English name unless someone set it apart
    if (locale == 'en' && row.containsKey('kitchen_label')) row['kitchen_label'] = names['en'];
    onChanged();
  }
}
