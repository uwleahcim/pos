import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../food_cost_aim.dart';
import 'compact.dart';

/// The food cost the location aims for, as a manager types it (docs/food-cost-aim.md): the percent of its
/// price a dish may cost to make. One box; empty is none. Saved on the hub, which every costs page and
/// every Dishes sold then reads it from. It changes no price and no sale: it is only what a cost is held
/// against.
class FoodCostAimDialog extends StatefulWidget {
  const FoodCostAimDialog({super.key, required this.api, required this.token, required this.aim});

  final PosApi api;
  final String token;
  final FoodCostAim aim;

  @override
  State<FoodCostAimDialog> createState() => _FoodCostAimDialogState();
}

class _FoodCostAimDialogState extends State<FoodCostAimDialog> {
  late final _box = TextEditingController(text: widget.aim.percent?.toString() ?? '');
  String? _wrong; // what is wrong with what is typed, or why the hub did not keep it
  bool _busy = false;

  /// What the line under the box says while nothing is wrong. The line is always there, so nothing under
  /// the box moves when it says something else (docs/nothing-shifts.md, "Under a box").
  static const _says = 'A whole number, $aimLeast to $aimMost. Empty is none';

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final typed = aimTyped(_box.text);
    if (identical(typed, notAnAim)) {
      // the same words, now in the colour of a mistake: as many lines as before, so nothing moves
      setState(() => _wrong = _says);
      return;
    }
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      final saved = await widget.api.saveFoodCostAim(widget.token, FoodCostAim(typed as int?));
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (mounted) {
        setState(() {
          _busy = false;
          _wrong = err.status == null
              ? 'No hub answered, so it is not saved'
              : err.detail?['message'] as String? ?? err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      title: const Text('Food cost to aim for'),
      insetPadding: boxInset(context),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context, const EdgeInsets.fromLTRB(20, 12, 20, 0)),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 460, expandedWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The percent of its price a dish may cost you to make, like 30. The costs page of the menu '
                'editor and Dishes sold then mark each dish over it and say the price that would meet it. '
                'It changes no price by itself.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('food-cost-aim-box'),
                controller: _box,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                decoration: InputDecoration(
                  labelText: 'Percent of the price',
                  suffixText: '%',
                  border: const OutlineInputBorder(),
                  helperText: _says,
                  helperMaxLines: 2,
                  errorText: _wrong,
                  errorMaxLines: 2,
                ),
                onChanged: (_) {
                  if (_wrong != null) setState(() => _wrong = null);
                },
                onSubmitted: (_) => _busy ? null : _save(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('food-cost-aim-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
