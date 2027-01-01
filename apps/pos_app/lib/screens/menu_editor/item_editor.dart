part of '../menu_editor.dart';

/// One dish: its names, where it prints, its sizes and prices, where it sits on the menus, its option groups.
class ItemEditor extends StatelessWidget {
  const ItemEditor({
    super.key,
    required this.catalog,
    required this.itemKey,
    required this.onChanged,
    required this.onDeleted,
    this.stations,
    this.aim,
    this.waits = const {},
    this.ownWaits = const {},
    this.courses,
  });

  final MenuCatalog catalog;
  final String itemKey;
  final VoidCallback onChanged;
  final VoidCallback onDeleted;

  /// The stations as the hub lists them, with the printer serving each; null when the hub did not say.
  final StationList? stations;

  /// The food cost the location aims for, whole percent; null while none is set. A size over it says the
  /// price that would meet it.
  final int? aim;

  /// The prices that wait for their day, by the size each is the price of ("WINGS:6pc"), as the hub listed
  /// them when the menu was read and since on "Start on a day" (docs/prices-ahead.md). A size among them
  /// says so under its price.
  final Map<String, WaitingFor> waits;

  /// The same of the prices menus have of their own, by what each is called ([ownPriceId]): said under the box
  /// of that price.
  final Map<String, WaitingFor> ownWaits;

  /// The location's courses, where it serves in courses and the hub keeps a dish's own (docs/own-course.md);
  /// null where the dish has no course to name.
  final Coursing? courses;

  @override
  Widget build(BuildContext context) {
    final item = catalog.get('item', itemKey)!;
    final category = catalog.get('category', item['category'] as String);
    final sizes = catalog.variantsOf(itemKey);
    final entries = catalog.entriesOf(itemKey);
    final own = catalog.attachmentsOf('item', itemKey);
    final inherited = catalog.attachmentsOf('category', item['category'] as String);
    final with_ = goesWith(catalog, item);
    final theme = Theme.of(context);
    final names = ReportCard(
      key: const ValueKey('part:names'),
      head: 14,
      foot: 14,
      children: [
        _names(
          item,
          onChanged,
          kitchen: true,
          more: [
            _dropdown<String>(
              label: 'Category',
              width: null,
              value: item['category'] as String,
              items: {for (final c in catalog.categories()) c['code'] as String: nameOf(c)},
              onChanged: (v) {
                item['category'] = v;
                onChanged();
              },
            ),
            if (courses case final courses?)
              _courseBox(
                row: item,
                courses: courses,
                label: 'Course',
                none: _noCourse(courses, catalog.courseOf(item['category'] as String), 'Category\'s course'),
                onChanged: onChanged,
              ),
          ],
        ),
      ],
    );
    final printsAt = ReportCard(
      key: const ValueKey('part:prints-at'),
      children: [
        const ReportHeading('Prints at'),
        const SizedBox(height: 6),
        // (as wide as the box of a name over it on a tablet, and as the card on a phone)
        _Boxes(
          least: const [_half, _half],
          children: [
            _dropdown<String?>(
              label: 'Station',
              width: null,
              value: item['station'] as String?,
              items: {
                null: 'Category\'s station (${_stationName(catalog, category?['station'] as String?)})',
                for (final s in catalog.stations()) s['code'] as String: nameOf(s),
                _newStation: 'A new station…',
              },
              asks: _newStation,
              onChanged: (v) async {
                if (v == _newStation) {
                  final code = await newStation(context, catalog);
                  if (code == null) return;
                  item['station'] = code;
                } else {
                  item['station'] = v;
                }
                onChanged();
              },
            ),
          ],
        ),
        _note(
          context,
          _printsAtLine(catalog, (item['station'] ?? category?['station']) as String?, stations),
          key: const ValueKey('prints-at'),
        ),
      ],
    );
    final sizesAndPrices = ReportCard(
      key: const ValueKey('part:sizes'),
      foot: 4,
      children: [
        const ReportHeading('Sizes and prices'),
        SwitchListTile(
          key: ValueKey('$itemKey/asks-price'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Its price is typed when it is rung'),
          subtitle: const Text(
            'For a market price. The order screen asks for the price each time, and the prices below are not used.',
          ),
          value: asksPrice(item),
          onChanged: (v) {
            setAsks(item, price: v, name: v && asksName(item));
            onChanged();
          },
        ),
        SwitchListTile(
          key: ValueKey('$itemKey/asks-name'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Its name is typed too'),
          subtitle: const Text(
            'An off-menu dish, like Open Food. Whoever rings it types what it is and its price: '
            'that is what the check, the bill and the kitchen ticket say.',
          ),
          value: asksName(item),
          onChanged: (v) {
            setAsks(item, price: v || asksPrice(item), name: v);
            onChanged();
          },
        ),
        const SizedBox(height: 10),
        for (final v in sizes) ...[
          LayoutBuilder(
            // (a size of its own, bin and all, that moves up under the finger: docs/a-second-tap.md)
            key: ValueKey('${v['id']}/row'),
            builder: (context, box) {
              // A price that waits for its day says so at its box, with the amount and the day
              // (docs/prices-ahead.md, "What waits, where a price is typed"). Where the page is wide the
              // sizes stand as a table and the line stands close under the price box of its row; where the
              // row breaks, the line has its place in it right after the price box, before the switch. What
              // waits is known as the page is drawn, and nothing typed here changes it: the line never
              // comes or goes under a hand.
              final wide = box.maxWidth >= 520;
              final line = switch (waits[v['id']]) {
                final waiting? => waitsLine(context, waiting, key: ValueKey('${v['id']}/waits')),
                null => null,
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: line != null && wide ? 4 : 8),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 200,
                          child: _text('${v['id']}/name', 'Size', nameOf(v), (t) => _setName(v, 'en', t)),
                        ),
                        SizedBox(
                          width: 120,
                          child: _price(
                            '${v['id']}/price',
                            v,
                            'base_price',
                            saved: catalog.saved('variant', v['id'] as String),
                            onChanged: onChanged,
                          ),
                        ),
                        if (line != null && !wide) line,
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('On sale'),
                            Switch(
                              value: v['active'] != false,
                              onChanged: (on) {
                                v['active'] = on;
                                onChanged();
                              },
                            ),
                            if (sizes.length > 1)
                              IconButton(
                                tooltip: 'Remove this size',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () {
                                  removeVariant(catalog, v['id'] as String);
                                  onChanged();
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (line != null && wide) Padding(padding: const EdgeInsets.only(left: 212, bottom: 12), child: line),
                ],
              );
            },
          ),
          // what one of this size costs to make, under its price (docs/cost-per-dish.md); a hub from before
          // it kept costs refuses the field, and gets no box
          if (catalog.keepsCosts)
            LayoutBuilder(
              builder: (context, box) => Padding(
                padding: EdgeInsets.only(left: box.maxWidth < 520 ? 0 : 212, bottom: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 140,
                      child: _cost(
                        '${v['id']}/cost',
                        v,
                        saved: catalog.saved('variant', v['id'] as String),
                        onChanged: onChanged,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: leavesLine(
                        context,
                        leavesWords(v, asks: asksPrice(item)),
                        meetsAimWords(v, aim, asks: asksPrice(item)),
                        key: ValueKey('${v['id']}/leaves'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (catalog.keepsCosts)
          _note(
            context,
            'Cost to make is what one of that size costs you. Only this editor and a manager\'s reports show '
            'it: Sales and Dishes sold then say what the dishes leave. Leave it empty where you do not know.',
            key: const ValueKey('costs-note'),
            top: 0,
          ),
        _left(
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add a size'),
            onPressed: () {
              final code = _uniqueCode(catalog, 'variant', 'size', prefix: '$itemKey:');
              final price = sizes.isEmpty ? '0.00' : sizes.last['base_price'] as String;
              catalog.put(
                'variant',
                newVariant(itemKey, code, 'New size', price, sizes.length, costs: catalog.keepsCosts),
              );
              onChanged();
            },
          ),
        ),
      ],
    );
    final onTheMenu = ReportCard(
      key: const ValueKey('part:on-the-menu'),
      foot: 4,
      children: [
        const ReportHeading('On the menu'),
        const SizedBox(height: 6),
        for (final e in entries) ...[
          Padding(
            key: ValueKey('${e['id']}/row'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 100,
                  child: _text('${e['id']}/number', 'Number', e['number'] as String? ?? '', (t) {
                    e['number'] = t.trim().isEmpty ? null : t.trim();
                    onChanged();
                  }, labelOver: true),
                ),
                _dropdown<String>(
                  label: 'Section',
                  value: e['section'] as String,
                  items: {
                    for (final s in catalog.sections())
                      if (s['menu'] == e['menu'])
                        s['id'] as String: '${nameOf(catalog.get('menu', s['menu'] as String))} › ${nameOf(s)}',
                  },
                  onChanged: (v) {
                    e['section'] = v;
                    onChanged();
                  },
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Shown'),
                    Switch(
                      value: e['visible'] != false,
                      onChanged: (on) {
                        e['visible'] = on;
                        onChanged();
                      },
                    ),
                    IconButton(
                      tooltip: 'Take off this menu',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () {
                        catalog.delete('entry', e['id'] as String);
                        onChanged();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!asksPrice(item) && ownPriceSizes(catalog, e).isNotEmpty)
            // the price this menu has of its own for each size (docs/menus.md): empty is the size's price,
            // which stands in the box in the grey of what is not typed
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: Wrap(
                spacing: 12,
                runSpacing: 14,
                children: [
                  for (final v in ownPriceSizes(catalog, e))
                    SizedBox(
                      width: 200,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ownPrice(
                            catalog,
                            e,
                            v,
                            label: sizes.length == 1
                                ? 'Price on ${nameOf(catalog.get('menu', e['menu'] as String))}'
                                : '${nameOf(v)} on ${nameOf(catalog.get('menu', e['menu'] as String))}',
                            onChanged: onChanged,
                          ),
                          // one that waits for its day says so under its box, as a size's does
                          if (ownWaits[ownPriceId(e['id'] as String, v['id'] as String)] case final waiting?)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: waitsLine(context, waiting, key: ValueKey('${e['id']}/${v['id']}/own/waits')),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
        if (!asksPrice(item))
          _note(
            context,
            entries.any((e) => ownPriceSizes(catalog, e).isNotEmpty)
                ? 'Leave a price here empty for the usual one. What you type rings only from that menu\'s tab.'
                : 'On a second menu, such as Lunch, a dish can have another price.',
            key: const ValueKey('own-price-note'),
            top: 0,
          ),
        _left(
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Put on a menu'),
            onPressed: () async {
              final section = await showDialog<String>(
                context: context,
                builder: (_) => _PickDialog(
                  title: 'Which section?',
                  options: {
                    for (final s in catalog.sections())
                      s['id'] as String: '${nameOf(catalog.get('menu', s['menu'] as String))} › ${nameOf(s)}',
                  },
                ),
              );
              if (section == null) return;
              catalog.put('entry', newEntry(catalog, itemKey, catalog.get('section', section)!, ''));
              onChanged();
            },
          ),
        ),
      ],
    );
    final optionGroups = ReportCard(
      key: const ValueKey('part:groups'),
      children: [
        const ReportHeading('Option groups'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in own)
              InputChip(
                key: ValueKey(keyOf('attachment', a)),
                label: Text(nameOf(catalog.get('group', a['group'] as String))),
                onDeleted: () {
                  catalog.delete('attachment', keyOf('attachment', a));
                  onChanged();
                },
              ),
            for (final a in inherited)
              Chip(
                avatar: const Icon(Icons.subdirectory_arrow_right, size: 16),
                label: Text('${nameOf(catalog.get('group', a['group'] as String))} (from ${nameOf(category)})'),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Add a group'),
              onPressed: () async {
                final taken = {...own, ...inherited}.map((a) => a['group']).toSet();
                var group = await showDialog<String>(
                  context: context,
                  builder: (_) => _PickDialog(
                    title: 'Ask for which options?',
                    options: {
                      for (final g in catalog.groups())
                        if (!taken.contains(g['code'])) g['code'] as String: nameOf(g),
                      _fromCategory: 'A new group offering the dishes of a category…',
                    },
                  ),
                );
                if (group == null) return;
                if (group == _fromCategory) {
                  // the maki combination offers the Roll category: every roll on sale, kept in step with it
                  if (!context.mounted) return;
                  final category = await showDialog<String>(
                    context: context,
                    builder: (_) => _PickDialog(
                      title: 'Offer the dishes of which category?',
                      options: {for (final c in catalog.categories()) c['code'] as String: nameOf(c)},
                    ),
                  );
                  if (category == null) return;
                  group = newSourcedGroup(catalog, category);
                }
                catalog.put('attachment', {
                  'owner_kind': 'item',
                  'owner': itemKey,
                  'group': group,
                  'overrides': <String, dynamic>{},
                  'excluded': false,
                  'sort': own.length,
                });
                onChanged();
              },
            ),
          ],
        ),
      ],
    );
    final goesWithCard = ReportCard(
      key: const ValueKey('part:goes-with'),
      children: [
        const ReportHeading('Goes with'),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _note(
            context,
            'Once this dish is rung, the order screen shows these under the dishes, one tap each. '
            'Nothing is added unless somebody taps it. Up to $goesWithMost, shown in this order.',
            top: 0,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final code in with_)
              InputChip(
                key: ValueKey('$itemKey/goes-with/$code'),
                label: Text(
                  catalog.get('item', code)?['active'] == false
                      ? '${nameOf(catalog.get('item', code))} (not on sale)'
                      : nameOf(catalog.get('item', code)),
                ),
                onDeleted: () {
                  setGoesWith(item, [...with_.where((c) => c != code)]);
                  onChanged();
                },
              ),
            if (with_.length < goesWithMost)
              ActionChip(
                key: ValueKey('$itemKey/goes-with/add'),
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Add a dish'),
                onPressed: () async {
                  final picked = await showDialog<String>(
                    context: context,
                    builder: (_) => _SearchPickDialog(
                      title: 'Goes with which dish?',
                      options: wholeDishes(catalog, except: {itemKey, ...with_}),
                    ),
                  );
                  if (picked == null) return;
                  setGoesWith(item, [...with_, picked]);
                  onChanged();
                },
              ),
          ],
        ),
      ],
    );
    return EditorParts(
      lead: [
        _Title(
          nameOf(item),
          end: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('On sale'),
              const SizedBox(width: 6),
              Switch(
                value: item['active'] != false,
                onChanged: (v) {
                  item['active'] = v;
                  onChanged();
                },
              ),
            ],
          ),
        ),
      ],
      first: [names, sizesAndPrices],
      second: [printsAt, onTheMenu, optionGroups, goesWithCard],
      // in one column the parts stand in the order a dish is set up in: where it prints before what it costs
      single: [names, printsAt, sizesAndPrices, onTheMenu, optionGroups, goesWithCard],
      foot: [
        const SizedBox(height: 8),
        _left(
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
            icon: const Icon(Icons.delete_forever),
            label: const Text('Delete this dish'),
            onPressed: () async {
              final sure = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('Delete ${nameOf(item)}?'),
                  scrollable: true,
                  content: const Text(
                    'It goes from every menu with its sizes. Old checks keep it. '
                    'To stop selling it for now, switch "On sale" off instead.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
                  ],
                ),
              );
              if (sure != true) return;
              removeItem(catalog, itemKey);
              onDeleted();
            },
          ),
        ),
      ],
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
    onChanged();
  }
}
