part of '../menu_editor.dart';

/// English, Chinese and (for dishes) kitchen-ticket names. [renamed] hears each change: the language, the
/// name it had and the name it has now.
Widget _names(
  Map<String, dynamic> row,
  VoidCallback onChanged, {
  bool kitchen = false,
  void Function(String locale, String? was, String? now)? renamed,
}) {
  final id = row['id'] ?? row['code'];
  void set(String locale, String text) {
    final names = Map<String, dynamic>.from(row['names'] as Map? ?? const {});
    final was = names[locale] as String?;
    if (text.trim().isEmpty) {
      names.remove(locale);
    } else {
      names[locale] = text.trim();
    }
    row['names'] = names;
    renamed?.call(locale, was, names[locale] as String?);
    onChanged();
  }

  final names = (row['names'] as Map?)?.cast<String, dynamic>() ?? const {};
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      spacing: 16,
      runSpacing: 12,
      children: [
        SizedBox(width: 280, child: _text('$id/en', 'English name', names['en'] as String? ?? '', (t) => set('en', t))),
        SizedBox(width: 220, child: _text('$id/zh', '中文名', names['zh'] as String? ?? '', (t) => set('zh', t))),
        if (kitchen)
          SizedBox(
            width: 220,
            child: _text(
              '$id/kitchen',
              'On the kitchen ticket',
              names['kitchen'] as String? ?? '',
              (t) => set('kitchen', t),
              hint: 'same as the name',
            ),
          ),
      ],
    ),
  );
}

Widget _heading(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Divider(height: 1),
      ],
    ),
  );
}

Widget _text(
  String key,
  String label,
  String value,
  ValueChanged<String> onChanged, {
  bool number = false,
  String? hint,
}) => TextFormField(
  key: ValueKey(key),
  initialValue: value,
  decoration: InputDecoration(labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder()),
  keyboardType: number ? TextInputType.number : TextInputType.text,
  onChanged: onChanged,
);

Widget _dropdown<T>({
  required String label,
  required T value,
  required Map<T, String> items,
  required ValueChanged<T> onChanged,
}) => SizedBox(
  width: 280,
  child: DropdownButtonFormField<T>(
    initialValue: items.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
    items: [
      for (final e in items.entries)
        DropdownMenuItem<T>(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => onChanged(v as T),
  ),
);
