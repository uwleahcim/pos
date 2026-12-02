part of '../menu_editor.dart';

final _money = RegExp(r'^\d+(\.\d{0,2})?$');

/// A price box: a change is kept only while the text is a price, and is kept as dollars and cents.
Widget _price(String key, String value, ValueChanged<String> onChanged, {String label = 'Price'}) => _MoneyBox(
  key: ValueKey('money/$key'),
  name: key,
  label: label,
  value: value,
  wrong: 'Not a price',
  fine: _money.hasMatch,
  onFine: (text) => onChanged(normalizePrice(text)),
);

/// A box for what a size costs to make: empty is "nobody said", and a change is kept only while the text is
/// empty or an amount, as dollars and cents.
Widget _cost(String key, String? value, ValueChanged<String?> onChanged) => _MoneyBox(
  key: ValueKey('money/$key'),
  name: key,
  label: 'Cost to make',
  value: value ?? '',
  wrong: 'Not an amount',
  fine: (text) => text.isEmpty || _money.hasMatch(text),
  onFine: (text) => onChanged(text.isEmpty ? null : normalizePrice(text)),
);

/// A box for what one portion of an option costs to make, in the row of its option: empty is "nobody
/// said", and a change is kept only while the text is empty or an amount (`costTyped`, as on the page of
/// every cost: ".35" is 0.35).
Widget _optionCost(String id, String? value, ValueChanged<String?> onChanged) => _MoneyBox(
  key: ValueKey('money/$id/cost'),
  name: '$id/cost',
  label: 'Costs you',
  value: value ?? '',
  wrong: 'Not an amount',
  fine: (text) => !identical(costTyped(text), notAnAmount),
  onFine: (text) => onChanged(costTyped(text) as String?),
);

/// A box for dollars and cents in a row of the editor. Once somebody typed in it what is no amount, the box
/// says so on its own edge, in place of its label, and in the colour of a mistake ([SaysInLabel]): a line
/// under the box would push every row under this one down, and pull them up again with the next digit
/// (docs/nothing-shifts.md, "Under a box").
class _MoneyBox extends StatefulWidget {
  const _MoneyBox({
    required super.key,
    required this.name,
    required this.label,
    required this.value,
    required this.wrong,
    required this.fine,
    required this.onFine,
  });

  /// The key of the box that is typed in.
  final String name;
  final String label;

  /// What the box starts with.
  final String value;

  /// What it says of what is no amount: "Not a price".
  final String wrong;

  /// Whether what is typed, less the spaces around it, can be kept.
  final bool Function(String text) fine;

  /// What is typed, less the spaces around it, each time it can be kept.
  final ValueChanged<String> onFine;

  @override
  State<_MoneyBox> createState() => _MoneyBoxState();
}

class _MoneyBoxState extends State<_MoneyBox> {
  /// Whether what stands in the box was typed and cannot be kept. What the box started with is not judged.
  bool _wrong = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: ValueKey(widget.name),
    initialValue: widget.value,
    decoration: InputDecoration(
      labelText: widget.label,
      prefixText: '\$',
      isDense: true,
      border: const OutlineInputBorder(),
    ).saying(_wrong ? widget.wrong : null),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: (typed) {
      final text = typed.trim();
      final fine = widget.fine(text);
      if (fine == _wrong) setState(() => _wrong = !fine);
      if (fine) widget.onFine(text);
    },
  );
}

/// "8.5" -> "8.50", "12" -> "12.00".
String normalizePrice(String text) {
  final parts = text.split('.');
  final cents = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  return '${int.parse(parts[0])}.$cents';
}
