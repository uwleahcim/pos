import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu.dart';
import '../menu_search.dart';
import 'expressive.dart';
import 'middle_words.dart';
import 'not_read.dart';

/// Finds one dish of the menu by what is typed, away from the order screen: its name in any word order, its
/// number, or what the kitchen calls it, the best match first ([MenuSearch]). Pops the dish tapped. A dish
/// that is on two menus (lunch and dinner) is offered once.
class DishFinderDialog extends StatefulWidget {
  const DishFinderDialog({super.key, required this.api, required this.title, this.offered = 6});

  final PosApi api;

  /// What the dish is looked up for: "86 a dish".
  final String title;

  /// The most dishes offered under what is typed: the keyboard leaves a phone room for no more.
  final int offered;

  @override
  State<DishFinderDialog> createState() => _DishFinderDialogState();
}

class _DishFinderDialogState extends State<DishFinderDialog> {
  final _typed = TextEditingController();
  MenuSearch<MenuEntry>? _menu;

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
        _menu = MenuSearch<MenuEntry>(
          dishes,
          (e) => SearchText(number: e.number, names: [e.name, e.secondName], labels: [e.kitchenName]),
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

  List<MenuEntry> get _found {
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

  /// Words in the room of the dishes: in its middle, and where a narrow phone with large type makes them
  /// taller than the room, the room scrolls instead of spilling.
  static Widget _said(Widget words) =>
      CustomScrollView(slivers: [SliverFillRemaining(hasScrollBody: false, child: words)]);

  /// What stands under the box: the dishes found, or why there are none (docs/one-look.md).
  Widget _under(List<MenuEntry> found) {
    if (_notRead != null) {
      return _said(NotRead(words: _notRead!, wordsKey: const ValueKey('dish-finder-not-read'), onAgain: _readMenu));
    }
    if (_menu == null) return const Center(child: ExpressiveLoadingIndicator());
    if (found.isEmpty) {
      return _said(
        _typed.text.trim().isEmpty
            ? const MiddleWords(
                icon: Icons.restaurant_menu,
                words: 'The dishes that match show here.',
                wordsKey: ValueKey('dish-finder-hint'),
              )
            : const MiddleWords(
                icon: Icons.search_off,
                words: 'No dish on the menu is called that.',
                wordsKey: ValueKey('dish-finder-none'),
              ),
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final entry in found)
          ListTile(
            key: ValueKey('dish-found:${entry.variants.first.variantId}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(entry.number == null ? entry.name : '${entry.number} · ${entry.name}'),
            subtitle: _state(entry).isEmpty ? null : Text(_state(entry)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).pop(entry),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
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
              decoration: const InputDecoration(
                labelText: 'Dish',
                hintText: 'A name or a number',
                prefixIcon: Icon(Icons.search),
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
