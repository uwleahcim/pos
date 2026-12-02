part of '../menu_editor.dart';

/// A category: its names and the station its dishes cook at unless a dish says otherwise.
class CategoryEditor extends StatelessWidget {
  const CategoryEditor({super.key, required this.catalog, required this.categoryKey, required this.onChanged});

  final MenuCatalog catalog;
  final String categoryKey;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final category = catalog.get('category', categoryKey)!;
    final attached = catalog.attachmentsOf('category', categoryKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Category: ${nameOf(category)}', style: Theme.of(context).textTheme.headlineSmall),
        _names(
          category,
          onChanged,
          renamed: (locale, was, now) => renameCategorySections(catalog, categoryKey, locale, was, now),
        ),
        const SizedBox(height: 12),
        _dropdown<String?>(
          label: 'Its dishes cook at',
          value: category['station'] as String?,
          items: {null: 'No station', for (final s in catalog.stations()) s['code'] as String: nameOf(s)},
          onChanged: (v) {
            category['station'] = v;
            onChanged();
          },
        ),
        _heading(context, 'On the menus'),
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
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Each menu is a tab on the order screen. A category on two menus (the soft drinks, with the food and '
            'at the bar) sells the same dishes from both. Where a dish prints is its station, whatever menu it '
            'was ordered from.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        _heading(context, 'Option groups every dish here asks for'),
        Wrap(
          spacing: 8,
          children: [
            for (final a in attached)
              InputChip(
                label: Text(nameOf(catalog.get('group', a['group'] as String))),
                onDeleted: () {
                  catalog.delete('attachment', keyOf('attachment', a));
                  onChanged();
                },
              ),
          ],
        ),
      ],
    );
  }
}
