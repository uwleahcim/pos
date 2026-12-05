import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../food_cost_aim.dart';
import '../menu_admin.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'save_bar.dart';
import 'under_a_box.dart';

/// A food cost for each category (docs/food-cost-aim.md, "A category's own"): the bar and the sushi do not
/// cost what the kitchen does, so a category may aim for a percent of its own. Every category of the menu
/// has a box; an empty one goes by the category above it that has a number, else by the location's. A
/// manager types and saves with the bar that comes up at the bottom ([SaveBarScaffold]); the hub keeps it,
/// and the menu editor's page of every cost and Dishes sold then hold each dish to its category's.
///
/// One dish may aim for a percent of its own too ("A dish's own"): a dish kept cheap on purpose, one that
/// must earn more. A category that has dishes opens to them with a tap, each with the same box, and the
/// arrow of a category counts its dishes that have one. The one Save saves the categories and the dishes
/// together. On a hub that keeps none for a dish ([FoodCostAim.keepsDishes]) the page is the categories
/// alone, as it was.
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
  final _dishBoxes = <String, TextEditingController>{}; // by the dish's code
  final _wrongDishes = <String>{};
  final _open = <String>{}; // the categories opened to their dishes, by code
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    for (final box in [..._boxes.values, ..._dishBoxes.values]) {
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
        // (a hub that keeps no food cost for a dish is offered no box for one)
        for (final item in widget.aim.keepsDishes ? catalog.all('item') : const <Map<String, dynamic>>[]) {
          final code = item['code'] as String;
          _dishBoxes[code] ??= TextEditingController(text: widget.aim.dishes[code]?.toString() ?? '');
        }
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _unread = err.status == null ? 'No hub answered' : err.message);
    }
  }

  /// What stands in [boxes], read: the ones with a percent of their own, by code. A box that holds none the
  /// hub would take is left out here and named by [_notPercents].
  static Map<String, int> _percents(Map<String, TextEditingController> boxes) => {
    for (final MapEntry(key: code, value: box) in boxes.entries)
      if (aimTyped(box.text) case final int percent) code: percent,
  };

  static Set<String> _notPercents(Map<String, TextEditingController> boxes) => {
    for (final MapEntry(key: code, value: box) in boxes.entries)
      if (identical(aimTyped(box.text), notAnAim)) code,
  };

  /// How many of [boxes] stand differently from what the hub [has].
  static int _changed(Map<String, TextEditingController> boxes, Map<String, int> has) =>
      boxes.entries.where((box) => box.value.text.trim() != (has[box.key]?.toString() ?? '')).length;

  /// The categories with a percent of their own, as the boxes stand.
  Map<String, int> get _typed => _percents(_boxes);

  /// "1 category and 2 dishes not saved": what waits beside Save.
  static String waitingWords(int categories, int dishes) => [
    if (categories > 0 || dishes == 0) '$categories ${categories == 1 ? 'category' : 'categories'}',
    if (dishes > 0) '$dishes ${dishes == 1 ? 'dish' : 'dishes'}',
  ].join(' and ');

  /// What an empty box goes by: the number typed for the nearest category above it, else the location's.
  int? _goesBy(String code) => _nearest(_catalog!.categoryChain(code).skip(1));

  /// What a dish's empty box goes by: the number typed for its category, else as [_goesBy] says of that.
  int? _dishGoesBy(Map<String, dynamic> item) => _nearest(_catalog!.categoryChain(item['category'] as String? ?? ''));

  int? _nearest(Iterable<String> chain) {
    final typed = _typed;
    for (final code in chain) {
      if (typed[code] case final own?) return own;
    }
    return widget.aim.percent;
  }

  Future<void> _save() async {
    final wrong = _notPercents(_boxes), wrongDishes = _notPercents(_dishBoxes);
    if (wrong.isNotEmpty || wrongDishes.isNotEmpty) {
      setState(() {
        _wrong
          ..clear()
          ..addAll(wrong);
        _wrongDishes
          ..clear()
          ..addAll(wrongDishes);
        // (a dish's box that is wrong is shown: its category opens where it was closed)
        for (final item in _catalog!.all('item')) {
          if (wrongDishes.contains(item['code'])) _open.add(item['category'] as String? ?? '');
        }
        _message = 'A food cost is a whole number from $aimLeast to $aimMost, or empty.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // (only the menu's categories and dishes are sent: one the menu lost has its number taken away with
      // this save)
      final saved = await widget.api.saveFoodCostAim(
        widget.token,
        FoodCostAim(widget.aim.percent, _typed, true, _percents(_dishBoxes), widget.aim.keepsDishes),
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
    final changes = _changed(_boxes, widget.aim.categories), dishChanges = _changed(_dishBoxes, widget.aim.dishes);
    final rest = widget.aim.percent;
    final dishes = widget.aim.keepsDishes; // the hub keeps a food cost for a dish: a category opens to its own
    return SaveBarScaffold(
      appBar: AppBar(title: const Text('Food cost for each category')),
      changed: changes + dishChanges > 0,
      onSave: _busy ? null : _save,
      saveKey: const ValueKey('food-cost-categories-save'),
      waiting: '${waitingWords(changes, dishChanges)} not saved',
      problems: [if (_message != null) (about: null, text: _message!)],
      unsaved: dishChanges == 0
          ? 'Your food costs for the categories are not saved.'
          : 'Your food costs for the categories and the dishes are not saved.',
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
                      'A category under another goes by the one above it. '
                      '${dishes ? 'Tap a category to give one of its dishes a percent of its own. ' : ''}'
                      'No price changes by itself.',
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
                              if (dishes) _dishes(context, category, depth),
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

  /// The most the count on an arrow grows with the size of type the device is set to: a mark, not a line to
  /// read, and the room beside the arrow is the names'.
  static const _markScale = 1.3;

  /// The room the arrow of a category takes before its name, on a hub that keeps a food cost for a dish: the
  /// arrow, and beside it the count of its dishes with their own, at the size the count is written in. A
  /// count of two figures has its room too, clear of the name.
  static double _arrowRoom(BuildContext context) =>
      22 + 22 * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, _markScale);

  Widget _line(BuildContext context, Map<String, dynamic> category, int depth) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final code = category['code'] as String;
    final off = category['active'] == false;
    final arrows = widget.aim.keepsDishes;
    final own = _catalog!.itemsIn(code);
    final open = _open.contains(code);
    // how many of its dishes have a number of their own, as the boxes stand: the mark on its arrow
    final typed = own.where((item) => aimTyped(_dishBoxes[item['code']]?.text ?? '') is int).length;
    final name = Text(
      nameOf(category) + (off ? ' (off)' : ''),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge,
    );
    return Padding(
      key: ValueKey('food-cost-category-line:$code'),
      // (a category under another stands in from it)
      padding: EdgeInsets.only(left: 16.0 * depth, top: 6, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: !arrows
                ? name
                // A tap on its name opens a category to its dishes. One that has none of its own keeps the
                // arrow's place, so the names stand in one line.
                : InkWell(
                    key: ValueKey('food-cost-category-open:$code'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: own.isEmpty ? null : () => setState(() => open ? _open.remove(code) : _open.add(code)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          SizedBox(
                            width: _arrowRoom(context),
                            child: own.isEmpty
                                ? null
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    // The news is a mark on the arrow: it lies over the room kept beside the
                                    // arrow and takes none, so a number typed for a dish moves nothing. It
                                    // stands up and to the right of the arrow, clear of it, and in the colour
                                    // of a count, not of trouble.
                                    child: Badge(
                                      key: ValueKey('food-cost-category-dishes:$code'),
                                      isLabelVisible: typed > 0,
                                      label: Text(
                                        '$typed',
                                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _markScale),
                                      ),
                                      offset: const Offset(12, -8),
                                      backgroundColor: scheme.primary,
                                      textColor: scheme.onPrimary,
                                      child: FoldArrow(
                                        out: open,
                                        size: 22,
                                        color: scheme.onSurfaceVariant,
                                        semanticLabel: [
                                          open ? 'Close' : 'Its dishes',
                                          if (typed > 0) '$typed with ${typed == 1 ? 'its' : 'their'} own',
                                        ].join(', '),
                                      ),
                                    ),
                                  ),
                          ),
                          Expanded(child: name),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          _box(
            ValueKey('food-cost-category:$code'),
            _boxes[code],
            goesBy: _goesBy(code),
            wrong: _wrong.contains(code),
            onChanged: () => _wrong.remove(code),
          ),
        ],
      ),
    );
  }

  /// The dishes of a category under its line, each with a box for a percent of its own: out while the
  /// category is open. An empty box goes by what its category goes by.
  Widget _dishes(BuildContext context, Map<String, dynamic> category, int depth) {
    final theme = Theme.of(context);
    final code = category['code'] as String;
    return Unfold(
      open: _open.contains(code),
      builder: (context) => Padding(
        key: ValueKey('food-cost-category-its-dishes:$code'),
        padding: EdgeInsets.only(left: 16.0 * depth + _arrowRoom(context), bottom: 6),
        child: Column(
          children: [
            for (final item in _catalog!.itemsIn(code))
              Padding(
                key: ValueKey('food-cost-dish-line:${item['code']}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        nameOf(item) + (item['active'] == false ? ' (off)' : ''),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _box(
                      ValueKey('food-cost-dish:${item['code']}'),
                      _dishBoxes[item['code']],
                      goesBy: _dishGoesBy(item),
                      wrong: _wrongDishes.contains(item['code']),
                      onChanged: () => _wrongDishes.remove(item['code']),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The box of a category or of a dish: a whole percent, or empty for none of its own.
  Widget _box(
    Key key,
    TextEditingController? controller, {
    required int? goesBy,
    required bool wrong,
    required VoidCallback onChanged,
  }) => SizedBox(
    width: 112,
    child: TextField(
      key: key,
      controller: controller,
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
      ).saying(wrong ? '$aimLeast to $aimMost' : null),
      // (what the bar says of the last save stays until the next one: taking it away while a box is
      // typed in would move the bar under the hand)
      onChanged: (_) => setState(onChanged),
    ),
  );
}
