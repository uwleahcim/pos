part of '../menu_panel.dart';

/// A row of the 86 box: a size of a dish, or a choice in one of the groups it stands in.
class _Marked {
  _Marked.size(VariantOffer size)
    : id = size.variantId,
      name = size.name,
      counts = size.counts,
      left = size.left,
      standing = Standing.of(size.status, size.until);

  _Marked.choice(MenuChoice choice)
    : id = choice.optionId,
      name = choice.group,
      counts = false,
      standing = Standing.of(choice.status, choice.until);

  final String id;
  final String name;

  /// The hub keeps a number left on it.
  final bool counts;
  int? left;
  Standing standing;
}

/// The 86 box for one dish, or for one choice (brown rice) wherever it stands: each size, or each group, is on
/// sale, out today and back by itself tomorrow, or out until somebody brings it back. One tap, sent at once;
/// where there are several, the row over them marks them all. Where the hub keeps numbers, how many are left of
/// a size can be typed: with a number the dish stays on sale, every one sold takes it down, one taken off a
/// check gives it back, the hub marks the dish sold out at zero, and the number clears overnight.
class EightySixDialog extends StatefulWidget {
  EightySixDialog({super.key, required this.api, required MenuEntry entry, this.by, this.onMarked})
    : what = entry.name,
      all = 'All sizes',
      timed = entry.variants.any((v) => v.timed),
      _rows = [for (final v in entry.variants) _Marked.size(v)];

  /// [places] is one choice in every group it stands in ([Menus.places]).
  EightySixDialog.choice({super.key, required this.api, required List<MenuChoice> places, this.by, this.onMarked})
    : what = places.first.name,
      all = 'Everywhere',
      timed = true,
      _rows = [for (final place in places) _Marked.choice(place)];

  final PosApi api;

  /// The dish or the choice, by name.
  final String what;

  /// What the row that marks all of them is called.
  final String all;

  /// The hub can mark for today only, and several in one go. An older one does neither: it is offered as it has it.
  final bool timed;
  final List<_Marked> _rows;

  /// Who is setting it, by name, for the board.
  final String? by;

  /// Told each time the hub took a mark: whether each of what was marked is on sale, by its id.
  final ValueChanged<Map<String, bool>>? onMarked;

  @override
  State<EightySixDialog> createState() => _EightySixDialogState();
}

class _EightySixDialogState extends State<EightySixDialog> {
  /// As the box opened, with what was marked in it since. (The widget is made again, of what the box opened with,
  /// when the app behind it is drawn anew: its rows are only where these come from.)
  late final List<_Marked> _rows = widget._rows;
  late final Map<String, TextEditingController> _number = {
    for (final row in _rows) row.id: TextEditingController(text: row.left == null ? '' : '${row.left}'),
  };
  String? _error;

  @override
  void dispose() {
    for (final number in _number.values) {
      number.dispose();
    }
    super.dispose();
  }

  /// Marks [rows] all the same way, with a number left where one was typed ([left]).
  Future<void> _mark(List<_Marked> rows, Standing standing, {int? left}) async {
    try {
      await widget.api.set86(
        rows.first.id,
        standing,
        also: [for (final row in rows.skip(1)) row.id],
        left: left,
        by: widget.by,
      );
    } on ApiException catch (err) {
      if (mounted) setState(() => _error = notDone(err, 'it is as it was'));
      return;
    }
    // (the box may have been closed while the hub was asked: the board has it, and whoever opened the box hears it)
    widget.onMarked?.call({for (final row in rows) row.id: standing == Standing.onSale});
    if (!mounted) return;
    setState(() {
      for (final row in rows) {
        row
          ..standing = standing
          ..left = left; // marked by hand either way: nobody is counting it now, unless a number was typed
        if (left == null) _number[row.id]!.clear();
      }
      _error = null;
    });
  }

  /// Puts the typed number on a size.
  void _count(_Marked row) {
    final n = int.tryParse(_number[row.id]!.text.trim());
    if (n == null || n < 1 || n > 999) {
      setState(() => _error = 'Type how many are left, from 1 to 999.');
      return;
    }
    unawaited(_mark([row], Standing.onSale, left: n));
  }

  /// The three buttons of [rows], lit where all of them stand that way. One that is lit does nothing: on sale
  /// with a number left is on sale, and a tap there does not take the number off.
  Widget _standings(String key, List<_Marked> rows) => Wrap(
    spacing: 6,
    children: [
      for (final standing in Standing.values)
        if (widget.timed || standing != Standing.today)
          ChoiceChip(
            key: ValueKey('${standing.name}:$key'),
            label: Text(standing.label),
            labelPadding: const EdgeInsets.symmetric(horizontal: 4), // the three beside each other on a phone
            selected: rows.every((row) => row.standing == standing),
            onSelected: (on) {
              if (on) unawaited(_mark(rows, standing));
            },
          ),
    ],
  );

  /// How many are left of a size. On a phone the box is too narrow for all three: taking the number off goes
  /// underneath.
  Widget _numberLeft(_Marked row) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        // as wide as its label, which stands in the empty box
        width: labelWide(context, 'Number left', least: 132),
        child: TextField(
          key: ValueKey('left:${row.id}'),
          controller: _number[row.id],
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
          decoration: const InputDecoration(labelText: 'Number left', isDense: true),
          onSubmitted: (_) => _count(row),
        ),
      ),
      FilledButton.tonal(key: ValueKey('left-set:${row.id}'), onPressed: () => _count(row), child: const Text('Set')),
      if (row.left != null)
        TextButton(
          key: ValueKey('left-off:${row.id}'),
          onPressed: () => _mark([row], Standing.onSale),
          child: const Text('No number'),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = _rows;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text('86 ${widget.what}'),
      // no wider than its buttons need: the words under them go on as many lines as that takes
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rows.length > 1 && widget.timed) ...[
                      Text(widget.all, style: theme.textTheme.titleSmall),
                      _standings('all', rows),
                      const Divider(height: 17),
                    ],
                    for (final row in rows) ...[
                      if (rows.length > 1) Text(row.name, style: theme.textTheme.titleSmall),
                      _standings(row.id, [row]),
                      if (row.counts) Padding(padding: const EdgeInsets.only(top: 6), child: _numberLeft(row)),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      [
                        if (widget.timed) 'Out today is back on sale by itself tomorrow.',
                        'Stays out is back when somebody brings it back.',
                        if (rows.any((row) => row.counts))
                          'With a number the dish stays on sale: every one sold takes it down, and at zero it is '
                              'sold out. The number clears overnight.',
                      ].join(' '),
                      style: small,
                    ),
                  ],
                ),
              ),
            ),
            // (under what scrolls, and so in sight on the smallest phone)
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    );
  }
}

/// The 86 button at the foot of a dish's sheet: the sheet closes and the dish's 86 box opens.
class _EightySixButton extends StatelessWidget {
  const _EightySixButton(this.dish, this.onPressed);

  final String dish;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '86 $dish',
    child: OutlinedButton.icon(
      icon: const Icon(Icons.block, size: 16),
      label: const Text('86'),
      onPressed: () {
        Navigator.of(context).pop();
        onPressed();
      },
    ),
  );
}

/// The 86 box of a choice, from where it is picked: brown rice in every group it stands in, or, for a choice that
/// is a dish, that dish's. How it stands now is asked of the hub first, so the box opens on what is so. Only a
/// choice the menus have can be marked ([Menus.marks]); [onMarked] is told what was, as it is.
Future<void> eightySixChoice(
  BuildContext context,
  PosApi api,
  OptionDetail option, {
  String? by,
  ValueChanged<Map<String, bool>>? onMarked,
}) async {
  final Menus menus;
  try {
    menus = (await api.menus()).$2;
  } on ApiException {
    return; // nothing answers and no menu is saved: there is nobody to tell
  }
  // (on a hub that lags something else may have been opened meanwhile: what opened first stands)
  if (!context.mounted || !_inFront(context) || !menus.marks(option)) return;
  final dish = menus.dishOf(option);
  await showDialog<void>(
    context: context,
    builder: (_) => dish == null
        ? EightySixDialog.choice(api: api, places: menus.places(option.optionId), by: by, onMarked: onMarked)
        : EightySixDialog(api: api, entry: dish, by: by, onMarked: onMarked),
  );
}

/// Whether the screen that [context] stands in is the one in front, with nothing opened over it.
bool _inFront(BuildContext context) => ModalRoute.of(context)?.isCurrent ?? true;
