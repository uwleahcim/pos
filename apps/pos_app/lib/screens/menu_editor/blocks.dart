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
        labelOver: true, // (in the box the two would be cut to the same words where it is narrow)
        hint: 'same as the name',
      ),
      _text(
        '$id/kitchen_zh',
        'On the kitchen ticket, Chinese',
        names['kitchen_zh'] as String? ?? '',
        (t) => set('kitchen_zh', t),
        labelOver: true,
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
  bool labelOver = false, // on the edge of the empty box too, where the box is hardly wider than the word
  String? hint,
}) => _WordsBox(
  key: ValueKey(('words', key)), // (the field in it has the name alone)
  name: key,
  label: label,
  value: value,
  onChanged: onChanged,
  number: number,
  labelOver: labelOver,
  hint: hint,
);

/// A box of words, which keeps the field in it. The page it stands on is built again for every letter typed in
/// any of its boxes, a field is more than thirty widgets, and there are up to a hundred of them on the page of an
/// option group: so the field is built again only when it says something else (docs/menu-editor-look.md, "As a
/// letter is typed"). What is done with a letter is asked as the letter comes, of the page as it is then.
class _WordsBox extends StatefulWidget {
  const _WordsBox({
    required super.key,
    required this.name,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.number,
    required this.labelOver,
    required this.hint,
  });

  /// The key of the field that is typed in.
  final String name;
  final String label;

  /// What the field starts with. (What is in it from then on is what was typed.)
  final String value;
  final ValueChanged<String> onChanged;
  final bool number;
  final bool labelOver;
  final String? hint;

  @override
  State<_WordsBox> createState() => _WordsBoxState();
}

class _WordsBoxState extends State<_WordsBox> {
  Widget? _field;

  static Object _says(_WordsBox box) => (box.name, box.label, box.number, box.labelOver, box.hint);

  @override
  void didUpdateWidget(_WordsBox old) {
    super.didUpdateWidget(old);
    if (_says(old) != _says(widget)) _field = null;
  }

  @override
  Widget build(BuildContext context) => _field ??= TextFormField(
    key: ValueKey(widget.name),
    initialValue: widget.value,
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      isDense: true,
      floatingLabelBehavior: widget.labelOver ? FloatingLabelBehavior.always : null,
      border: const OutlineInputBorder(),
    ),
    keyboardType: widget.number ? TextInputType.number : TextInputType.text,
    onChanged: (text) => widget.onChanged(text),
  );
}

/// A box to pick one of [items] in. It is [width] wide, or as wide as what holds it where that is null (a
/// box in a line of boxes). An item that is no pick but asks for one ("A new station…") is given as [asks].
Widget _dropdown<T>({
  required String label,
  required T value,
  required Map<T, String> items,
  required ValueChanged<T> onChanged,
  T? asks,
  double? width = 280,
  Key? key,
}) => SizedBox(
  key: key,
  width: width,
  child: _PickBox<T>(label: label, value: value, items: items, asks: asks, onChanged: onChanged),
);

/// A box to pick in, which keeps what it is made of as a box of words does ([_WordsBox]): it lays out every one
/// of its items to be as tall as the tallest, and a dish's category is one of forty.
class _PickBox<T> extends StatefulWidget {
  const _PickBox({
    required this.label,
    required this.value,
    required this.items,
    required this.asks,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> items;

  /// The item that asks for something first. The box goes on saying what it said until that is there: it may be
  /// given up.
  final T? asks;
  final ValueChanged<T> onChanged;

  @override
  State<_PickBox<T>> createState() => _PickBoxState<T>();
}

class _PickBoxState<T> extends State<_PickBox<T>> {
  Widget? _field;

  /// How often [_PickBox.asks] was tapped: the field shows what was tapped last, so another takes its place.
  int _asked = 0;

  @override
  void didUpdateWidget(_PickBox<T> old) {
    super.didUpdateWidget(old);
    if (old.label != widget.label || old.value != widget.value || !mapEquals(old.items, widget.items)) _field = null;
  }

  @override
  Widget build(BuildContext context) => _field ??= DropdownButtonFormField<T>(
    key: ValueKey(_asked),
    initialValue: widget.items.containsKey(widget.value) ? widget.value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: widget.label, isDense: true, border: const OutlineInputBorder()),
    items: [
      for (final e in widget.items.entries)
        DropdownMenuItem<T>(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (widget.asks != null && v == widget.asks) {
        setState(() {
          _asked++;
          _field = null;
        });
      }
      widget.onChanged(v as T);
    },
  );
}

/// The box a category or a dish names its course in (docs/own-course.md), in a line of boxes: one of the
/// location's [courses], or none of its own, which [none] words by where its dishes go then. A course named
/// here that the location has since taken off its list is still what the menu says, so the box says that,
/// until another is picked.
Widget _courseBox({
  required Map<String, dynamic> row,
  required Coursing courses,
  required String label,
  required String none,
  required VoidCallback onChanged,
}) {
  final own = row['course'] as String?;
  return _dropdown<String?>(
    key: ValueKey('${row['code']}/course'),
    label: label,
    width: null,
    value: own,
    items: {
      null: none,
      for (final c in courses.courses) c.id: c.name,
      if (own != null && !courses.courses.any((c) => c.id == own)) own: 'A course no longer served',
    },
    onChanged: (v) {
      row['course'] = v;
      onChanged();
    },
  );
}

/// What the box of a course says while none is named: the course the dishes go to then, [inherited] from
/// the category (above), else the one the location starred, where a new dish goes.
String _noCourse(Coursing courses, String? inherited, String whose) {
  final from = courses.courses.where((c) => c.id == inherited).firstOrNull;
  if (from != null) return '$whose (${from.name})';
  final starred = courses.courses.where((c) => c.id == courses.defaultCourse).firstOrNull;
  return 'The starred course (${starred?.name ?? courses.courses.first.name})';
}
