part of '../menu_editor.dart';

final _money = RegExp(r'^\d+(\.\d{0,2})?$');

/// A price box for [field] of [row] (a size's `base_price`, what an option adds): what is typed is kept
/// only while it is a price, as dollars and cents. [saved] is the row as the menu had it, null for one that
/// is new: what the row has again while the box holds what is no price ([_MoneyBox]).
Widget _price(
  String key,
  Map<String, dynamic> row,
  String field, {
  required Map<String, dynamic>? saved,
  required VoidCallback onChanged,
  String label = 'Price',
}) => _MoneyBox(
  key: ValueKey('money/$key'),
  name: key,
  label: label,
  row: row,
  field: field,
  saved: saved,
  value: row[field] as String? ?? '0.00',
  wrong: 'Not a price',
  reads: (text) => _money.hasMatch(text) ? normalizePrice(text) : notAnAmount,
  onChanged: onChanged,
);

/// A box for the price the menu of [entry] has of its own for [size] (docs/menus.md): empty is none, and the
/// size rings there at its usual price, which the empty box shows in the grey of what is not typed. What is
/// typed is kept only while it is empty or a price.
Widget _ownPrice(
  MenuCatalog catalog,
  Map<String, dynamic> entry,
  Map<String, dynamic> size, {
  required String label,
  required VoidCallback onChanged,
}) {
  final id = size['id'] as String;
  final name = '${entry['id']}/$id/own';
  final saved = catalog.saved('entry', entry['id'] as String);
  // the box writes a row of one price; what it leaves there goes into the entry's own prices
  final row = <String, dynamic>{'price': ownPrice(entry, id)};
  return _MoneyBox(
    key: ValueKey('money/$name'),
    name: name,
    label: label,
    row: row,
    field: 'price',
    saved: saved == null ? null : {'price': ownPrice(saved, id)},
    value: ownPrice(entry, id) ?? '',
    wrong: 'Not a price',
    hint: '${size['base_price']} as usual',
    reads: (text) => text.isEmpty
        ? null
        : _money.hasMatch(text)
        ? normalizePrice(text)
        : notAnAmount,
    onChanged: () {
      setOwnPrice(entry, id, row['price'] as String?);
      onChanged();
    },
  );
}

/// A box for what a size costs to make, the `cost` of [row]: empty is "nobody said", and what is typed is
/// kept only while it is empty or an amount, as dollars and cents.
Widget _cost(
  String key,
  Map<String, dynamic> row, {
  required Map<String, dynamic>? saved,
  required VoidCallback onChanged,
}) => _MoneyBox(
  key: ValueKey('money/$key'),
  name: key,
  label: 'Cost to make',
  row: row,
  field: 'cost',
  saved: saved,
  value: row['cost']?.toString() ?? '',
  wrong: 'Not an amount',
  reads: (text) => text.isEmpty
      ? null
      : _money.hasMatch(text)
      ? normalizePrice(text)
      : notAnAmount,
  onChanged: onChanged,
);

/// A box for what one portion of an option costs to make, in the row of its option: empty is "nobody
/// said", and what is typed is kept only while it is empty or an amount (`costTyped`, as on the page of
/// every cost: ".35" is 0.35).
Widget _optionCost(
  String id,
  Map<String, dynamic> row, {
  required Map<String, dynamic>? saved,
  required VoidCallback onChanged,
}) => _MoneyBox(
  key: ValueKey('money/$id/cost'),
  name: '$id/cost',
  label: 'Costs you',
  row: row,
  field: 'cost',
  saved: saved,
  value: row['cost']?.toString() ?? '',
  wrong: 'Not an amount',
  reads: costTyped,
  onChanged: onChanged,
);

/// A box for dollars and cents in a row of the editor, which writes [field] of [row] itself. Once somebody
/// typed in it what is no amount, the box says so on its own edge, in place of its label, and in the colour
/// of a mistake ([SaysInLabel]): a line under the box would push every row under this one down, and pull
/// them up again with the next digit (docs/nothing-shifts.md, "Under a box").
///
/// What is no amount is not kept, and neither is anything the box held on the way to it: while it says
/// so, the row has what the menu has for it ([saved]), or what it had as the box was built where the row is
/// new. A price of $24.95 emptied a key at a time passes "2", and a dish is not saved at two dollars for
/// that (docs/prices-page.md, "A box that holds no amount").
class _MoneyBox extends StatefulWidget {
  const _MoneyBox({
    required super.key,
    required this.name,
    required this.label,
    required this.row,
    required this.field,
    required this.saved,
    required this.value,
    required this.wrong,
    required this.reads,
    required this.onChanged,
    this.hint,
  });

  /// The key of the box that is typed in.
  final String name;
  final String label;

  /// The size or the option, and what of it the box holds and writes.
  final Map<String, dynamic> row;
  final String field;

  /// The row as the menu had it when it was read; null for one that is new.
  final Map<String, dynamic>? saved;

  /// What the box starts with.
  final String value;

  /// What it says of what is no amount: "Not a price".
  final String wrong;

  /// What is typed, less the spaces around it, as the menu keeps it; [notAnAmount] for what is not kept.
  final Object? Function(String text) reads;

  /// What an empty box means, said in it from the start; null where the box says nothing.
  final String? hint;

  /// Called each time the row was given another amount.
  final VoidCallback onChanged;

  @override
  State<_MoneyBox> createState() => _MoneyBoxState();
}

class _MoneyBoxState extends State<_MoneyBox> {
  /// Whether what stands in the box was typed and cannot be kept. What the box started with is not judged.
  bool _wrong = false;

  /// The field, kept while it says the same (as a box of words keeps its own: `blocks.dart`).
  Widget? _field;

  /// What the row had as the box was built: what a row that is new goes back to. (The box is keyed by its
  /// row, and a row that is new is gone with the menu read again: a box never gets another such row.)
  Object? _first;

  @override
  void initState() {
    super.initState();
    _first = widget.row[widget.field];
  }

  static Object _says(_MoneyBox box) => (box.name, box.label, box.hint, box.wrong);

  @override
  void didUpdateWidget(_MoneyBox old) {
    super.didUpdateWidget(old);
    if (_says(old) != _says(widget)) _field = null;
  }

  void _typed(String typed) {
    final amount = widget.reads(typed.trim());
    final wrong = identical(amount, notAnAmount);
    if (wrong != _wrong) {
      setState(() {
        _wrong = wrong;
        _field = null;
      });
    }
    final keeps = !wrong
        ? amount
        : widget.saved != null
        ? widget.saved![widget.field]
        : _first;
    if (widget.row[widget.field] != keeps) {
      widget.row[widget.field] = keeps;
      widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) => _field ??= TextFormField(
    key: ValueKey(widget.name),
    initialValue: widget.value,
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      // (its label stays on the edge of an empty box: it is whole there, and so is the hint)
      floatingLabelBehavior: FloatingLabelBehavior.always,
      prefixText: '\$',
      isDense: true,
      border: const OutlineInputBorder(),
    ).saying(_wrong ? widget.wrong : null),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: _typed,
  );
}

/// "8.5" -> "8.50", "12" -> "12.00".
String normalizePrice(String text) {
  final parts = text.split('.');
  final cents = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  return '${int.parse(parts[0])}.$cents';
}
