part of '../menu_editor.dart';

/// English, Chinese and (for dishes) kitchen-ticket names, two boxes to a line where the card has the room
/// and one where it has not, with [more] after them in the same lines (a dish's category, a category's
/// station). A dish's ticket has a name in each language ([kitchenNames]): a paper's layout prints both,
/// the Chinese first, or one of them. [renamed] hears each change: the language, the name it had and the
/// name it has now.
Widget _names(
  Map<String, dynamic> row,
  VoidCallback onChanged, {
  bool kitchen = false,
  List<Widget> more = const [],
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
  final boxes = [
    _text('$id/en', 'English name', names['en'] as String? ?? '', (t) => set('en', t)),
    _text('$id/zh', '中文名', names['zh'] as String? ?? '', (t) => set('zh', t)),
    if (kitchen) ...[
      _text(
        '$id/kitchen',
        'On the kitchen ticket, English',
        names['kitchen'] as String? ?? '',
        (t) => set('kitchen', t),
        hint: 'same as the name',
      ),
      _text(
        '$id/kitchen_zh',
        'On the kitchen ticket, Chinese',
        names['kitchen_zh'] as String? ?? '',
        (t) => set('kitchen_zh', t),
        hint: 'none',
      ),
    ],
    ...more,
  ];
  // (an odd one out keeps the width of the box over it: the lines are of two boxes each)
  return _Boxes(least: [for (var i = 0; i < boxes.length + boxes.length % 2; i++) _half], children: boxes);
}

/// The least a box of names is wide: two of them stand side by side in a card on a tablet, one on a phone.
const _half = 240.0;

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

/// A box to pick one of [items] in. It is [width] wide, or as wide as what holds it where that is null (a
/// box in a line of boxes).
Widget _dropdown<T>({
  required String label,
  required T value,
  required Map<T, String> items,
  required ValueChanged<T> onChanged,
  double? width = 280,
}) => SizedBox(
  width: width,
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
