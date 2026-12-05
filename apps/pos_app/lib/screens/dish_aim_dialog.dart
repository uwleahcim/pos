import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../food_cost_aim.dart';
import 'compact.dart';

/// What [DishAimDialog] closes with once the hub kept what was typed: the dish's own number now, null where
/// it has none of its own any more.
typedef DishAimSaved = ({int? percent});

/// What [DishAimDialog] closes with where the hub took its session for no manager's (the hour ran out, or
/// the session was never one): nothing is saved, and whoever opened the box asks for a manager's PIN and
/// opens it again holding what was [typed], so nobody types the number twice.
typedef DishAimNoManager = ({String typed});

/// One dish's own food cost to aim for, typed from under the dish in Dishes sold (docs/food-cost-aim.md, "A
/// dish's number from Dishes sold"): the percent of its price this dish may cost to make, where it is not
/// like the rest of its category. One box, as the restaurant's own number has ([FoodCostAimDialog]); empty
/// is none of its own. The hub is told the one dish and nothing else, so no other number can change with
/// it. It changes no price and no sale: it is only what the dish's cost is held against.
class DishAimDialog extends StatefulWidget {
  const DishAimDialog({
    super.key,
    required this.api,
    required this.token,
    required this.dish,
    required this.name,
    this.own,
    this.otherwise,
    this.ofCategory = false,
    this.typed,
  });

  final PosApi api;

  /// A manager's session: the hub takes a number from nobody else.
  final String token;

  /// The dish's code on the menu, and its name.
  final String dish;
  final String name;

  /// The number of its own the dish has now; null where it has none.
  final int? own;

  /// What the dish goes by without one of its own, null where nothing: its category's own ([ofCategory]),
  /// else the restaurant's.
  final int? otherwise;
  final bool ofCategory;

  /// What the box holds as it opens, where that is not the dish's own number: what was typed before the hub
  /// asked for a manager's PIN again ([DishAimNoManager]).
  final String? typed;

  /// What the line under the box says while nothing is wrong. The line is always there, so nothing under
  /// the box moves when it says something else (docs/nothing-shifts.md, "Under a box").
  static const says = 'A whole number, $aimLeast to $aimMost. Empty is none of its own';

  /// What the dish goes by with the box empty, as the box says it.
  static String otherwiseWords(int? otherwise, {required bool ofCategory}) => otherwise == null
      ? 'With the box empty it is held against nothing: neither the restaurant nor its category has a number.'
      : 'With the box empty it goes by ${ofCategory ? 'its category\'s' : 'the restaurant\'s'} $otherwise%.';

  @override
  State<DishAimDialog> createState() => _DishAimDialogState();
}

class _DishAimDialogState extends State<DishAimDialog> {
  late final _box = TextEditingController(text: widget.typed ?? widget.own?.toString() ?? '');
  String? _wrong; // what is wrong with what is typed, or why the hub did not keep it
  bool _busy = false;

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final typed = aimTyped(_box.text);
    if (identical(typed, notAnAim)) {
      // the same words, now in the colour of a mistake: as many lines as before, so nothing moves
      setState(() => _wrong = DishAimDialog.says);
      return;
    }
    final percent = typed as int?; // (null: the box is empty, and the dish loses its own)
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await widget.api.saveDishFoodCost(widget.token, widget.dish, percent);
      if (mounted) Navigator.of(context).pop<Object>((percent: percent));
    } on ApiException catch (err) {
      if (!mounted) return;
      // (the session is no manager's, or its hour is over: whoever opened the box asks for the PIN)
      if (err.status == 401 || err.status == 403) return Navigator.of(context).pop<Object>((typed: _box.text));
      setState(() {
        _busy = false;
        _wrong = switch (err.status) {
          null => 'No hub answered, so it is not saved',
          404 => 'Update the hub first: it is older than this button',
          _ => err.detail?['message'] as String? ?? err.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      title: const Text('Its own food cost'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 460, expandedWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.name,
                key: const ValueKey('dish-aim-name'),
                style: theme.textTheme.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                'The percent of its price this dish may cost you to make: for a dish you keep cheap on '
                'purpose, or one that must earn more. The dish is then held to it, and its category is held '
                'without the dish. '
                '${DishAimDialog.otherwiseWords(widget.otherwise, ofCategory: widget.ofCategory)} '
                'It changes no price by itself.',
                key: const ValueKey('dish-aim-about'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('dish-aim-box'),
                controller: _box,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                decoration: InputDecoration(
                  labelText: 'Percent of the price',
                  suffixText: '%',
                  border: const OutlineInputBorder(),
                  helperText: DishAimDialog.says,
                  helperMaxLines: 2,
                  errorText: _wrong,
                  errorMaxLines: 2,
                ),
                // What is wrong with the number goes as it is typed over: the line says the same words then,
                // so nothing moves. What the hub said stays until Save is pressed again: taken away while
                // somebody types, a longer line would move what is under it.
                onChanged: (_) {
                  if (_wrong == DishAimDialog.says) setState(() => _wrong = null);
                },
                onSubmitted: (_) => _busy ? null : _save(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('dish-aim-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
