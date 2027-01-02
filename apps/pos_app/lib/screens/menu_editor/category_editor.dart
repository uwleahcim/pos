part of '../menu_editor.dart';

/// A category: its names, and the station its dishes cook at and the course they go to unless a dish says
/// otherwise.
class CategoryEditor extends StatelessWidget {
  const CategoryEditor({
    super.key,
    required this.catalog,
    required this.categoryKey,
    required this.onChanged,
    this.courses,
  });

  final MenuCatalog catalog;
  final String categoryKey;
  final VoidCallback onChanged;

  /// The location's courses, where it serves in courses and the hub keeps a dish's own (docs/own-course.md);
  /// null where the category has no course to name.
  final Coursing? courses;

  @override
  Widget build(BuildContext context) {
    final category = catalog.get('category', categoryKey)!;
    final attached = catalog.attachmentsOf('category', categoryKey);
    final names = ReportCard(
      key: const ValueKey('part:names'),
      head: 14,
      foot: 14,
      children: [
        _names(
          category,
          onChanged,
          renamed: (locale, was, now) => renameCategorySections(catalog, categoryKey, locale, was, now),
          more: [
            _dropdown<String?>(
              label: 'Its dishes cook at',
              width: null,
              value: category['station'] as String?,
              items: {null: 'No station', for (final s in catalog.stations()) s['code'] as String: nameOf(s)},
              onChanged: (v) {
                category['station'] = v;
                onChanged();
              },
            ),
            if (courses case final courses?)
              _courseBox(
                row: category,
                courses: courses,
                label: 'Its dishes go to course',
                none: _noCourse(courses, switch (category['parent']) {
                  final String parent => catalog.courseOf(parent),
                  _ => null,
                }, 'As the category above'),
                onChanged: onChanged,
              ),
          ],
        ),
      ],
    );
    final onTheMenus = ReportCard(
      key: const ValueKey('part:on-the-menus'),
      children: [
        const ReportHeading('On the menus'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in catalog.menus())
              FilterChip(
                key: ValueKey('on-menu-${m['code']}'),
                label: Text(nameOf(m)),
                selected: catalog.categoryOn(categoryKey, m['code'] as String),
                onSelected: (on) {
                  if (on) {
                    putCategoryOnMenu(catalog, categoryKey, m['code'] as String);
                  } else {
                    takeCategoryOffMenu(catalog, categoryKey, m['code'] as String);
                  }
                  onChanged();
                },
              ),
          ],
        ),
        _note(
          context,
          'Each menu is a tab on the order screen. A category on two menus (the soft drinks, with the food and '
          'at the bar) sells the same dishes from both. Where a dish prints is its station, whatever menu it '
          'was ordered from.',
        ),
      ],
    );
    final groups = ReportCard(
      key: const ValueKey('part:groups'),
      children: [
        const ReportHeading('Option groups every dish here asks for'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in attached)
              InputChip(
                key: ValueKey(keyOf('attachment', a)), // (each with a cross of its own: docs/a-second-tap.md)
                label: Text(nameOf(catalog.get('group', a['group'] as String))),
                onDeleted: () {
                  catalog.delete('attachment', keyOf('attachment', a));
                  onChanged();
                },
              ),
            ActionChip(
              key: ValueKey('$categoryKey/add-group'),
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Add a group'),
              onPressed: () async {
                final taken = attached.map((a) => a['group']).toSet();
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
                  if (!context.mounted) return;
                  final source = await showDialog<String>(
                    context: context,
                    builder: (_) => _PickDialog(
                      title: 'Offer the dishes of which category?',
                      options: {for (final c in catalog.categories()) c['code'] as String: nameOf(c)},
                    ),
                  );
                  if (source == null) return;
                  group = newSourcedGroup(catalog, source);
                }
                catalog.put('attachment', {
                  'owner_kind': 'category',
                  'owner': categoryKey,
                  'group': group,
                  'overrides': <String, dynamic>{},
                  'excluded': false,
                  'sort': attached.length,
                });
                onChanged();
              },
            ),
          ],
        ),
      ],
    );
    return EditorParts(lead: [_Title('Category: ${nameOf(category)}')], first: [names, onTheMenus], second: [groups]);
  }
}
