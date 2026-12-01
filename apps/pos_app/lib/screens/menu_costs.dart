import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../menu_admin.dart';
import '../money.dart';
import 'menu_editor.dart' show asksPrice, leavesOfAPriceTyped, leavesWords;

/// Every cost on one page (docs/cost-per-dish.md, "All the costs on one page"): each dish and size of the
/// menu with a box for what one of it costs to make, so the whole menu is costed in one sitting and not a
/// dish at a time. It is a part of the menu editor and edits the editor's own catalog: a cost typed here is
/// the one the dish's own page shows, and the editor's Save, Check and History are this page's too.

/// A dish as the page lists it: the dish and its sizes, in menu order.
class CostDish {
  const CostDish(this.item, this.sizes);
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> sizes;
}

/// A category as the page lists it: its own dishes, and how many of their sizes say a cost.
class CostCategory {
  const CostCategory(this.category, this.dishes);
  final Map<String, dynamic> category;
  final List<CostDish> dishes;

  String get code => category['code'] as String;
  int get sizes => dishes.fold(0, (n, dish) => n + dish.sizes.length);
  int get costed => dishes.fold(0, (n, dish) => n + dish.sizes.where(hasCost).length);
}

/// Whether somebody said what a size costs. Nothing typed is "not known", never free; 0.00 is a cost.
bool hasCost(Map<String, dynamic> size) => size['cost'] != null;

/// The menu as the page lists it: every category that has a dish of its own, in menu order, with each of
/// its dishes and their sizes.
List<CostCategory> costCategories(MenuCatalog catalog) {
  final sizes = catalog.variantsByItem();
  return [
    for (final category in catalog.categories())
      CostCategory(category, [
        for (final item in catalog.itemsIn(category['code'] as String))
          if (sizes[item['code']] case final own?) CostDish(item, own),
      ]),
  ].where((category) => category.dishes.isNotEmpty).toList();
}

/// "Cost typed for 12 of 564 sizes": how far along the menu is, for the editor's tile and the page's top.
String costsLine(Iterable<CostCategory> categories) {
  final all = categories.fold(0, (n, category) => n + category.sizes);
  final costed = categories.fold(0, (n, category) => n + category.costed);
  return 'Cost typed for $costed of $all ${all == 1 ? 'size' : 'sizes'}';
}

/// What was typed in a cost box, as the menu keeps it: null for an empty box (nobody said), dollars and
/// cents for an amount the hub would take (".35" is 0.35; `typedCents` of lib/money.dart: a number, not
/// finer than cents, not below nothing), and [notAnAmount] for anything else, which is not kept.
Object? costTyped(String typed) {
  if (typed.trim().isEmpty) return null;
  final amount = typedCents(typed);
  return amount == null ? notAnAmount : money(amount);
}

/// What [costTyped] says of text that is no amount.
const notAnAmount = Object();

/// What the line beside a box says while the box holds no amount.
const notAnAmountWords = 'Not an amount, so it is not kept';

class CostsPage extends StatefulWidget {
  const CostsPage({super.key, required this.catalog, required this.onChanged, required this.onClose});

  /// The editor's own catalog: a cost typed here is changed there, and saved with the editor's Save.
  final MenuCatalog catalog;

  /// Called after a cost changed, so the editor counts what there is to save.
  final VoidCallback onChanged;

  /// Back to the dishes.
  final VoidCallback onClose;

  @override
  State<CostsPage> createState() => _CostsPageState();
}

/// A line of the page's list: a category's heading, or one size of a dish.
class _Line {
  const _Line.head(CostCategory this.category, {required this.open}) : dish = null, size = null, first = false;
  const _Line.size(CostDish this.dish, Map<String, dynamic> this.size, {required this.first})
    : category = null,
      open = false;

  final CostCategory? category;
  final bool open;
  final CostDish? dish;
  final Map<String, dynamic>? size;

  /// The first line of its dish, which says the dish's name.
  final bool first;

  Key get key => category != null ? ValueKey('costs-category:${category!.code}') : ValueKey('costs-row/${size!['id']}');
}

class _CostsPageState extends State<CostsPage> {
  final _open = <String>{}; // the categories opened, by code: the page begins with categories alone
  String _query = '';

  /// "No cost yet": the sizes that had no cost when the filter was turned on. A size stays listed once its
  /// cost is typed, so no row leaves from under the hand that types; the filter turned on again reads anew.
  Set<String>? _missing;

  bool _matches(Map<String, dynamic> item, String q) =>
      '${item['code']}'.toLowerCase().contains(q) ||
      ((item['names'] as Map?)?.values.any((name) => '$name'.toLowerCase().contains(q)) ?? false);

  List<_Line> _lines(List<CostCategory> categories) {
    final q = _query.trim().toLowerCase();
    final missing = _missing;
    final lines = <_Line>[];
    for (final category in categories) {
      final dishes = <CostDish>[];
      for (final dish in category.dishes) {
        if (q.isNotEmpty && !_matches(dish.item, q)) continue;
        final sizes = missing == null ? dish.sizes : dish.sizes.where((v) => missing.contains(v['id'])).toList();
        if (sizes.isNotEmpty) dishes.add(CostDish(dish.item, sizes));
      }
      if (dishes.isEmpty) continue;
      final open = q.isNotEmpty || _open.contains(category.code); // what was searched for is shown
      lines.add(_Line.head(category, open: open));
      if (!open) continue;
      for (final dish in dishes) {
        for (final (n, size) in dish.sizes.indexed) {
          lines.add(_Line.size(dish, size, first: n == 0));
        }
      }
    }
    return lines;
  }

  void _toggle(String code) => setState(() => _open.contains(code) ? _open.remove(code) : _open.add(code));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final categories = costCategories(widget.catalog);
    final lines = _lines(categories);
    final index = {for (final (n, line) in lines.indexed) line.key: n};
    final searching = _query.trim().isNotEmpty;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 700; // a line for each size; under that, what it leaves goes under its name
        final stacked = !wide && MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
        final search = TextField(
          key: const ValueKey('costs-search'),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search dishes', isDense: true),
          onChanged: (text) => setState(() => _query = text),
        );
        final missing = FilterChip(
          key: const ValueKey('costs-missing'),
          label: const Text('No cost yet'),
          showCheckmark: false, // (a tick would widen the chip and push the search box)
          selected: _missing != null,
          onSelected: (on) => setState(() {
            _missing = on
                ? {
                    for (final size in widget.catalog.all('variant'))
                      if (!hasCost(size)) size['id'] as String,
                  }
                : null;
          }),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 16, 0),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('costs-back'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Dishes'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      costsLine(categories),
                      key: const ValueKey('costs-count'),
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              // side by side; one under the other where large type on a phone leaves no room for both
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [search, const SizedBox(height: 8), missing],
                    )
                  : Row(
                      children: [
                        Expanded(child: search),
                        const SizedBox(width: 12),
                        missing,
                      ],
                    ),
            ),
            const Divider(height: 1),
            Expanded(
              child: lines.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          searching
                              ? 'No dish matches "${_query.trim()}"${_missing == null ? '' : ' among the sizes with no cost'}.'
                              : _missing != null
                              ? 'Every size has a cost.'
                              : 'The menu has no dishes yet.',
                          key: const ValueKey('costs-none'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('costs-list'),
                      padding: const EdgeInsets.only(bottom: 32),
                      itemCount: lines.length + 1,
                      findChildIndexCallback: (key) {
                        final n = index[key];
                        return n == null ? null : n + 1;
                      },
                      itemBuilder: (context, n) {
                        if (n == 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Text(
                              'Type what one of each size costs you to make, then press Save. Leave a box empty '
                              'where you do not know: empty means not known, never free. Only this editor and a '
                              'manager\'s reports show a cost.',
                              key: const ValueKey('costs-page-note'),
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          );
                        }
                        final line = lines[n - 1];
                        final category = line.category;
                        if (category != null) {
                          return _CategoryRow(
                            key: line.key,
                            category: category,
                            open: line.open,
                            countWidth: box.maxWidth * 0.55,
                            // while a search shows what it found, a heading has nothing to open or close
                            onTap: searching ? null : () => _toggle(category.code),
                          );
                        }
                        return _CostRow(
                          key: line.key,
                          item: line.dish!.item,
                          size: line.size!,
                          first: line.first,
                          wide: wide,
                          onChanged: widget.onChanged,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// A category's heading: its name and how many of its sizes have a cost. A tap opens it in place.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.category,
    required this.open,
    required this.countWidth,
    required this.onTap,
  });

  final CostCategory category;
  final bool open;

  /// The most of the line the count may take; the name has the rest.
  final double countWidth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  nameOf(category.category).toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 0.6),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: countWidth),
                child: Text(
                  'cost for ${category.costed} of ${category.sizes}',
                  key: ValueKey('costs-category-count:${category.code}'),
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One size of a dish: its name and price, the box for its cost, and what it leaves.
class _CostRow extends StatefulWidget {
  const _CostRow({
    super.key,
    required this.item,
    required this.size,
    required this.first,
    required this.wide,
    required this.onChanged,
  });

  final Map<String, dynamic> item;
  final Map<String, dynamic> size;
  final bool first;
  final bool wide;
  final VoidCallback onChanged;

  @override
  State<_CostRow> createState() => _CostRowState();
}

class _CostRowState extends State<_CostRow> {
  late final TextEditingController _box = TextEditingController(text: _kept);
  bool _bad = false; // the box holds what is no amount: said in the line beside it, and not kept

  String get _kept => widget.size['cost']?.toString() ?? '';

  @override
  void didUpdateWidget(_CostRow old) {
    super.didUpdateWidget(old);
    // The menu was read again (after a save, or Reload): the box says what the hub keeps.
    if (!identical(old.size, widget.size)) {
      _box.text = _kept;
      _bad = false;
    }
  }

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  void _typed(String text) {
    final cost = costTyped(text);
    final bad = identical(cost, notAnAmount);
    if (!bad && widget.size['cost'] != cost) {
      widget.size['cost'] = cost;
      widget.onChanged();
    }
    if (mounted) setState(() => _bad = bad);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = widget.item, size = widget.size;
    final asks = asksPrice(item);
    final id = '${size['id']}';
    final small = theme.textTheme.bodySmall!;

    final name = Text(
      nameOf(item),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: item['active'] == false
          ? theme.textTheme.bodyMedium?.copyWith(color: scheme.outline, decoration: TextDecoration.lineThrough)
          : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    final sizeName = nameOf(size) + (size['active'] == false ? ' (off sale)' : '');
    final price = asks ? 'price typed when rung' : '\$${size['base_price']}';
    final border = _bad ? OutlineInputBorder(borderSide: BorderSide(color: scheme.error, width: 2)) : null;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final box = SizedBox(
      width: 64 + 48 * scale, // (as wide as its amount needs at the size of type the device is set to)
      child: TextField(
        key: ValueKey('costs/$id'),
        controller: _box,
        decoration: InputDecoration(
          hintText: 'Cost',
          prefixText: '\$',
          isDense: true,
          border: const OutlineInputBorder(),
          enabledBorder: border,
          focusedBorder: border,
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next, // Enter goes on to the next box
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), LengthLimitingTextInputFormatter(8)],
        onChanged: _typed,
      ),
    );
    // What the size leaves, or that the box holds no amount. Its room is there from the start, words or
    // none, so nothing under it moves while a cost is typed: two lines, three where the type is large, and
    // always as much as the longest of the sentences this size can say takes on this screen, so that a
    // small phone cuts none of them short.
    final leaves = _Room(
      style: small,
      lines: scale > 1.3 ? 3 : 2,
      longest: asks ? leavesOfAPriceTyped : notAnAmountWords,
      child: Text(
        _bad ? notAnAmountWords : leavesWords(size, asks: asks),
        key: ValueKey('costs-leaves/$id'),
        overflow: TextOverflow.fade,
        style: small.copyWith(color: _bad ? scheme.error : scheme.onSurfaceVariant),
      ),
    );

    if (widget.wide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, widget.first ? 10 : 2, 16, 2),
        child: Row(
          children: [
            Expanded(flex: 3, child: widget.first ? name : const SizedBox.shrink()),
            const SizedBox(width: 12),
            SizedBox(width: 120, child: Text(sizeName, maxLines: 2, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 12),
            SizedBox(
              width: 84,
              child: Text(price, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 16),
            box,
            const SizedBox(width: 16),
            Expanded(flex: 4, child: leaves),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(16, widget.first ? 10 : 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.first) Padding(padding: const EdgeInsets.only(bottom: 4), child: name),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$sizeName · $price', maxLines: 2, overflow: TextOverflow.ellipsis),
                    leaves,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              box,
            ],
          ),
        ],
      ),
    );
  }
}

/// Room for [lines] lines of [style] and for the sentence [longest] at the width there is, whether [child]
/// has that many lines of words, fewer or none.
class _Room extends StatelessWidget {
  const _Room({required this.style, required this.lines, required this.longest, required this.child});

  final TextStyle style;
  final int lines;
  final String longest;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Stack(
      children: [
        ExcludeSemantics(
          child: Text(List.filled(lines, ' ').join('\n'), style: style.copyWith(color: Colors.transparent)),
        ),
        ExcludeSemantics(
          child: Text(longest, style: style.copyWith(color: Colors.transparent)),
        ),
        Positioned.fill(
          child: Align(alignment: Alignment.centerLeft, child: child),
        ),
      ],
    ),
  );
}
