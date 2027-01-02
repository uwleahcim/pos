import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu.dart';
import '../menu_search.dart';
import 'compact.dart';
import 'expressive.dart';
import 'middle_words.dart';
import 'not_read.dart';

/// Finds one dish of the menu by what is typed, away from the order screen: its name in any word order, its
/// number, or what the kitchen calls it, the best match first ([MenuSearch]). Pops the dish tapped. A dish
/// that is on two menus (lunch and dinner) is offered once.
///
/// With [choices], what a dish only comes with is found too (brown rice), by its name, and pops as the list of the
/// places it stands in ([Menus.places]).
class DishFinderDialog extends StatefulWidget {
  const DishFinderDialog({super.key, required this.api, required this.title, this.choices = false, this.offered = 6});

  final PosApi api;

  /// What the dish is looked up for: "Which dish counts?".
  final String title;
  final bool choices;

  /// The most dishes offered under what is typed: the keyboard leaves a phone room for no more.
  final int offered;

  @override
  State<DishFinderDialog> createState() => _DishFinderDialogState();
}

class _DishFinderDialogState extends State<DishFinderDialog> {
  final _typed = TextEditingController();
  MenuSearch<Object>? _menu; // a [MenuEntry] each, or a choice's places

  /// That the menu could not be read, in the words a place says it in ([notRead]); null while it is read
  /// and once it is here.
  String? _notRead;

  @override
  void initState() {
    super.initState();
    _readMenu();
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _readMenu() async {
    if (_notRead != null) setState(() => _notRead = null); // asked again: the mark of reading shows at once
    try {
      final (_, menus) = await widget.api.menus();
      if (!mounted) return;
      final seen = <String>{};
      final dishes = [
        for (final menu in menus)
          for (final section in menu.sections)
            for (final entry in section.allEntries)
              // an off-menu dish is typed when it is rung: there is nothing of it to run out
              if (!entry.asksName && entry.variants.isNotEmpty && seen.add(_sizes(entry))) entry,
      ];
      setState(() {
        _menu = MenuSearch<Object>(
          [...dishes, if (widget.choices) ...menus.choicesByName],
          (found) => switch (found) {
            MenuEntry(:final number, :final name, :final secondName, :final kitchenName) => SearchText(
              number: number,
              names: [name, secondName],
              labels: [kitchenName],
            ),
            _ => SearchText(names: [(found as List<MenuChoice>).first.name]),
          },
        );
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _notRead = notRead(err, 'The menu'));
    }
  }

  /// The room one dish offered is given: a row of one line. A row that also says what is left is taller,
  /// and with six of those the list scrolls.
  static const _rowHeight = 48.0;

  /// What tells two entries of one dish apart from two dishes: the sizes it is sold in.
  static String _sizes(MenuEntry entry) => entry.variants.map((v) => v.variantId).join('|');

  List<Object> get _found {
    final typed = _typed.text.trim();
    final menu = _menu;
    if (menu == null || typed.isEmpty) return const [];
    return menu.find(typed).take(widget.offered).toList();
  }

  /// What the menu says of a dish right now: sold out, or how many are left.
  static String _state(MenuEntry entry) {
    final out = entry.variants.where((v) => !v.available).length;
    if (out == entry.variants.length) return 'Sold out';
    if (out > 0) return '$out of ${entry.variants.length} sizes sold out';
    final left = [
      for (final v in entry.variants)
        if (v.left != null) v.left!,
    ];
    if (left.isEmpty) return '';
    left.sort();
    return '${left.first} left';
  }

  /// What a row says under the name of a choice: that it is one, where, and whether it is sold out.
  static String _where(List<MenuChoice> places) {
    final out = places.where((place) => !place.available).length;
    return [
      if (out == places.length) 'Sold out' else if (out > 0) 'Sold out in $out of ${places.length}',
      'A choice in ${places.map((place) => place.group).join(', ')}',
    ].join(' · ');
  }

  Widget _row(Object found) {
    final entry = found is MenuEntry ? found : null;
    final places = found is List<MenuChoice> ? found : const <MenuChoice>[];
    final said = entry == null ? _where(places) : _state(entry);
    return ListTile(
      key: ValueKey('dish-found:${entry?.variants.first.variantId ?? places.first.optionId}'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(switch (entry) {
        null => places.first.name,
        MenuEntry(number: null, :final name) => name,
        MenuEntry(:final number, :final name) => '$number · $name',
      }),
      subtitle: said.isEmpty ? null : Text(said),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).pop(found),
    );
  }

  /// What stands under the box: the dishes found, or why there are none (docs/one-look.md). Words that a
  /// narrow phone with large type makes taller than the room scroll in it ([MiddleWords]).
  Widget _under(List<Object> found) {
    if (_notRead != null) {
      return NotRead(words: _notRead!, wordsKey: const ValueKey('dish-finder-not-read'), onAgain: _readMenu);
    }
    if (_menu == null) return const Center(child: ExpressiveLoadingIndicator());
    if (found.isEmpty) {
      return _typed.text.trim().isEmpty
          ? MiddleWords(
              icon: Icons.restaurant_menu,
              words: widget.choices
                  ? 'The dishes and choices that match show here.'
                  : 'The dishes that match show here.',
              wordsKey: const ValueKey('dish-finder-hint'),
            )
          : MiddleWords(
              icon: Icons.search_off,
              words: widget.choices ? 'Nothing on the menu is called that.' : 'No dish on the menu is called that.',
              wordsKey: const ValueKey('dish-finder-none'),
            );
    }
    return ListView(padding: EdgeInsets.zero, children: [for (final each in found) _row(each)]);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: onItsSide(context),
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('dish-finder-typed'),
              controller: _typed,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: widget.choices ? 'Dish or choice' : 'Dish',
                hintText: 'A name or a number',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            // The room of the dishes offered is there from the start: the box that is typed in stays
            // where it is, whatever the typing finds and however the reading ends (docs/nothing-shifts.md).
            // Where the keyboard leaves a short phone less than that, the room is as tall as what is left,
            // and what is in it scrolls there: the box that is typed in stays in sight.
            Flexible(
              child: SizedBox(height: widget.offered * _rowHeight, child: _under(_found)),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}
