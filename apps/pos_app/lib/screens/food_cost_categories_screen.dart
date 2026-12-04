import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../food_cost_aim.dart';
import '../menu_admin.dart';
import 'expressive.dart';
import 'save_bar.dart';
import 'under_a_box.dart';

/// A food cost for each category (docs/food-cost-aim.md, "A category's own"): the bar and the sushi do not
/// cost what the kitchen does, so a category may aim for a percent of its own. Every category of the menu
/// has a box; an empty one goes by the category above it that has a number, else by the location's. A
/// manager types and saves with the bar that comes up at the bottom ([SaveBarScaffold]); the hub keeps it,
/// and the menu editor's page of every cost and Dishes sold then hold each dish to its category's.
class FoodCostCategoriesScreen extends StatefulWidget {
  const FoodCostCategoriesScreen({super.key, required this.api, required this.token, required this.aim});

  final PosApi api;
  final String token;

  /// The food cost to aim for as the hub has it: the location's, and the categories' own.
  final FoodCostAim aim;

  @override
  State<FoodCostCategoriesScreen> createState() => _FoodCostCategoriesScreenState();
}

/// The menu's categories as the page lists them: a category, then the categories under it, and how deep
/// each stands. One whose category above is not in the menu stands at the top.
List<({Map<String, dynamic> category, int depth})> categoriesInOrder(MenuCatalog catalog) {
  final all = catalog.categories();
  final codes = {for (final category in all) category['code']};
  final listed = <({Map<String, dynamic> category, int depth})>[];
  void under(String? above, int depth) {
    for (final category in all) {
      final its = category['parent'] as String?;
      final here = above == null ? its == null || !codes.contains(its) : its == above;
      if (!here || listed.any((line) => identical(line.category, category))) continue;
      listed.add((category: category, depth: depth));
      under(category['code'] as String, depth + 1);
    }
  }

  under(null, 0);
  // (categories that stand under one another in a ring have no top: each is listed all the same)
  for (final category in all) {
    if (!listed.any((line) => identical(line.category, category))) listed.add((category: category, depth: 0));
  }
  return listed;
}

class _FoodCostCategoriesScreenState extends State<FoodCostCategoriesScreen> {
  MenuCatalog? _catalog;
  String? _unread; // why the menu could not be read
  final _boxes = <String, TextEditingController>{};
  final _wrong = <String>{}; // the categories whose box holds no percent the hub would take
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    for (final box in _boxes.values) {
      box.dispose();
    }
    super.dispose();
  }

  Future<void> _read() async {
    setState(() => _unread = null);
    try {
      final catalog = MenuCatalog.fromJson(await widget.api.adminMenu(widget.token));
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        for (final category in catalog.categories()) {
          final code = category['code'] as String;
          _boxes[code] ??= TextEditingController(text: widget.aim.categories[code]?.toString() ?? '');
        }
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _unread = err.status == null ? 'No hub answered' : err.message);
    }
  }

  /// What stands in the boxes, read: the categories with a percent of their own. A box that holds none the
  /// hub would take is left out here and named by [_notPercents].
  Map<String, int> get _typed => {
    for (final MapEntry(key: code, value: box) in _boxes.entries)
      if (aimTyped(box.text) case final int percent) code: percent,
  };

  Set<String> get _notPercents => {
    for (final MapEntry(key: code, value: box) in _boxes.entries)
      if (identical(aimTyped(box.text), notAnAim)) code,
  };

  /// How many boxes stand differently from what the hub has.
  int get _changes =>
      _boxes.entries.where((box) => box.value.text.trim() != (widget.aim.categories[box.key]?.toString() ?? '')).length;

  /// What an empty box goes by: the number typed for the nearest category above it, else the location's.
  int? _goesBy(String code) {
    final catalog = _catalog!, typed = _typed;
    for (final above in catalog.categoryChain(code).skip(1)) {
      if (typed[above] case final own?) return own;
    }
    return widget.aim.percent;
  }

  Future<void> _save() async {
    final wrong = _notPercents;
    if (wrong.isNotEmpty) {
      setState(() {
        _wrong
          ..clear()
          ..addAll(wrong);
        _message = 'A food cost is a whole number from $aimLeast to $aimMost, or empty.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // (only the menu's categories are sent: one the menu lost has its number taken away with this save)
      final saved = await widget.api.saveFoodCostAim(
        widget.token,
        FoodCostAim(widget.aim.percent, _typed),
        withCategories: true,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = switch (err.status) {
          null => 'No hub answered, so it is not saved.',
          401 => 'The PIN has run out. Go back and open Location again.',
          403 => 'Only a manager or an owner sets a food cost to aim for.',
          _ => err.detail?['message'] as String? ?? err.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final catalog = _catalog;
    final changes = _changes;
    final rest = widget.aim.percent;
    return SaveBarScaffold(
      appBar: AppBar(title: const Text('Food cost for each category')),
      changed: changes > 0,
      onSave: _busy ? null : _save,
      saveKey: const ValueKey('food-cost-categories-save'),
      waiting: '$changes ${changes == 1 ? 'category' : 'categories'} not saved',
      problems: [if (_message != null) (about: null, text: _message!)],
      unsaved: 'Your food costs for the categories are not saved.',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: catalog == null
              ? Center(
                  child: _unread == null
                      ? const ExpressiveLoadingIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'The menu\'s categories could not be read: $_unread.',
                                key: const ValueKey('food-cost-categories-unread'),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(onPressed: _read, child: const Text('Try again')),
                            ],
                          ),
                        ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    Text(
                      'Type the percent of its price a dish of the category may cost you, where a category '
                      'is not like the rest: the bar, the sushi. '
                      '${rest == null ? 'A category with an empty box is held against nothing, because the '
                                'restaurant has no number yet (Food cost to aim for).' : 'A category with an '
                                'empty box goes by the restaurant\'s $rest%.'} '
                      'A category under another goes by the one above it. No price changes by itself.',
                      key: const ValueKey('food-cost-categories-intro'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Column(
                          children: [
                            for (final (index, (:category, :depth)) in categoriesInOrder(catalog).indexed) ...[
                              if (index > 0) const Divider(height: 1),
                              _line(context, category, depth),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, Map<String, dynamic> category, int depth) {
    final theme = Theme.of(context);
    final code = category['code'] as String;
    final goesBy = _goesBy(code);
    final off = category['active'] == false;
    return Padding(
      key: ValueKey('food-cost-category-line:$code'),
      // (a category under another stands in from it)
      padding: EdgeInsets.only(left: 16.0 * depth, top: 6, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              nameOf(category) + (off ? ' (off)' : ''),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge,
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 112,
            child: TextField(
              key: ValueKey('food-cost-category:$code'),
              controller: _boxes[code],
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              textAlign: TextAlign.end,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
              // What is wrong is said on the box's own edge: no line comes under it, so no box under it
              // moves (docs/nothing-shifts.md, "Under a box").
              decoration: InputDecoration(
                // what it goes by while it has none of its own, in the grey of a hint
                hintText: goesBy?.toString(),
                suffixText: '%',
                isDense: true,
                border: const OutlineInputBorder(),
              ).saying(_wrong.contains(code) ? '$aimLeast to $aimMost' : null),
              // (what the bar says of the last save stays until the next one: taking it away while a box is
              // typed in would move the bar under the hand)
              onChanged: (_) => setState(() => _wrong.remove(code)),
            ),
          ),
        ],
      ),
    );
  }
}
