part of '../menu_editor.dart';

/// "New dish" and "New option group": what is asked, and what goes into the menu for it.
mixin _MenuEditorAdding on _MenuEditorCore {
  Future<void> _newDish() async {
    final catalog = _catalog!;
    final made = await showDialog<_NewDish>(
      context: context,
      builder: (_) => _NewDishDialog(catalog: catalog),
    );
    // (the editor went from under its dialog: what was typed there is given to nobody)
    if (made == null || !mounted) return;
    final code = _uniqueCode(catalog, 'item', made.number.isNotEmpty ? made.number : 'D');
    final section = catalog.get('section', made.section)!;
    catalog.put('item', {
      'code': code,
      'category': made.category,
      'names': {'en': made.name, if (made.chinese.isNotEmpty) 'zh': made.chinese},
      'kind': 'standard',
      'aliases': [if (made.number.isNotEmpty) made.number],
      'description': <String, dynamic>{},
      'tax_class': null,
      'station': null,
      'prep_minutes': null,
      'tags': <String>[],
      'attrs': <String, dynamic>{},
      'active': true,
      'sort': catalog.itemsIn(made.category).length,
    });
    catalog.put('variant', newVariant(code, 'regular', 'Regular', made.price, 0, costs: catalog.keepsCosts));
    catalog.put('entry', newEntry(catalog, code, section, made.number));
    setState(() {
      _pane = _Pane.dishes;
      _selected = _Selection('item', code);
    });
  }

  Future<void> _newGroup() async {
    final catalog = _catalog!;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextDialog(title: 'New option group', label: 'Name, e.g. "Choice of rice"'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final code = _uniqueCode(catalog, 'group', _slug(name));
    catalog.put('group', {
      'code': code,
      'names': {'en': name},
      'min_select': 0,
      'max_select': 1,
      'free_count': 0,
      'allow_quantity': false,
      'allow_duplicates': false,
      'display': 'inline',
      'sort': catalog.groups().length,
    });
    setState(() {
      _pane = _Pane.options;
      _selected = _Selection('group', code);
    });
  }
}

class _NewDish {
  const _NewDish(this.name, this.chinese, this.category, this.price, this.section, this.number);
  final String name;
  final String chinese;
  final String category;
  final String price;
  final String section;
  final String number;
}

class _NewDishDialog extends StatefulWidget {
  const _NewDishDialog({required this.catalog});
  final MenuCatalog catalog;

  @override
  State<_NewDishDialog> createState() => _NewDishDialogState();
}

class _NewDishDialogState extends State<_NewDishDialog> {
  final _name = TextEditingController();
  final _chinese = TextEditingController();
  final _price = TextEditingController();
  final _number = TextEditingController();
  late String? _category = widget.catalog.categories().firstOrNull?['code'] as String?;
  late String? _section = widget.catalog.sections().firstOrNull?['id'] as String?;

  @override
  void dispose() {
    for (final c in [_name, _chinese, _price, _number]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ok =>
      _name.text.trim().isNotEmpty && _money.hasMatch(_price.text.trim()) && _category != null && _section != null;

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    return AlertDialog(
      scrollable: true, // on a small phone with the keyboard up (docs/how-much-fits.md)
      title: const Text('New dish'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'English name'),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _chinese,
              decoration: const InputDecoration(labelText: '中文名 (optional)'),
            ),
            TextField(
              controller: _price,
              decoration: const InputDecoration(labelText: 'Price', prefixText: '\$'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _number,
              decoration: const InputDecoration(labelText: 'Menu number (optional)'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in catalog.categories())
                  DropdownMenuItem(
                    value: c['code'] as String,
                    child: Text(nameOf(c), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _category = v),
            ),
            DropdownButtonFormField<String>(
              initialValue: _section,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'On the menu at'),
              items: [
                for (final s in catalog.sections())
                  DropdownMenuItem(
                    value: s['id'] as String,
                    child: Text(
                      '${nameOf(catalog.get('menu', s['menu'] as String))} › ${nameOf(s)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _section = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _ok
              ? () => Navigator.of(context).pop(
                  _NewDish(
                    _name.text.trim(),
                    _chinese.text.trim(),
                    _category!,
                    normalizePrice(_price.text.trim()),
                    _section!,
                    _number.text.trim(),
                  ),
                )
              : null,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
