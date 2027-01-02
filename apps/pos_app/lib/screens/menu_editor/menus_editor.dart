part of '../menu_editor.dart';

/// The menus the order screen shows as tabs (Food, Lunch, Drinks), and when each is there: always, or at the
/// hours typed here (docs/menus.md, "A menu's hours"). What is on a menu is said on the page of a category
/// and on a dish's own, and so is a price a dish has on one menu alone.
class MenusEditor extends StatelessWidget {
  const MenusEditor({super.key, required this.catalog, required this.onChanged});

  final MenuCatalog catalog;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => EditorParts(
    lead: const [
      _Title(
        'The menus and their hours',
        under:
            'Each menu is a tab on the order screen. Outside its hours the tab is gone, and a dish of it can be '
            'rung only from another menu it is on.',
      ),
    ],
    first: [for (final menu in tabs(catalog)) _hours(context, menu)],
  );

  Widget _hours(BuildContext context, Map<String, dynamic> menu) {
    final code = menu['code'] as String;
    final all = openings(menu);
    final theme = Theme.of(context);
    void change(int at, Map<String, dynamic> to) {
      changeOpening(menu, at, to);
      onChanged();
    }

    Future<void> pick(int at, {required bool start}) async {
      final was = start ? opensAt(all[at]) : closesAt(all[at]);
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: was ~/ 60 % 24, minute: was % 60),
        helpText: '${nameOf(menu)} ${start ? 'opens at' : 'closes at'}',
      );
      if (picked == null) return;
      final minutes = picked.hour * 60 + picked.minute;
      // (midnight picked as the end is the end of the day)
      change(at, start ? {'from': timeSent(minutes)} : {'to': timeSent(minutes == 0 ? midnight : minutes)});
    }

    Widget always(bool value, String id, String says) => ChoiceChip(
      key: ValueKey('menu-hours:$code:$id'),
      label: Text(says),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selected: all.isEmpty == value,
      onSelected: (_) {
        if (all.isEmpty == value) return;
        // (back at set hours: those the menu had, where it had any)
        final had = openings(catalog.saved('menu', code) ?? const {});
        setOpenings(
          menu,
          value
              ? const []
              : [
                  for (final o in had.isEmpty ? [newOpening()] : had) copyRow(o),
                ],
        );
        onChanged();
      },
    );

    return ReportCard(
      key: ValueKey('part:menu:$code'),
      children: [
        ReportHeading(nameOf(menu)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [always(true, 'always', 'Always'), always(false, 'set', 'At set hours')],
        ),
        for (final (i, opening) in all.indexed) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final MapEntry(key: day, value: says) in menuDays.entries)
                  FilterChip(
                    key: ValueKey('menu-day:$code:$i:$day'),
                    label: Text(says),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selected: daysOf(opening).contains(day),
                    onSelected: (on) {
                      final days = daysOf(opening);
                      on ? days.add(day) : days.remove(day);
                      change(i, {'days': days.toList()..sort()});
                    },
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  key: ValueKey('menu-from:$code:$i'),
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => pick(i, start: true),
                  child: Text('From ${menuHour(opensAt(opening))}'),
                ),
                OutlinedButton(
                  key: ValueKey('menu-until:$code:$i'),
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => pick(i, start: false),
                  child: Text('Until ${menuHour(closesAt(opening))}'),
                ),
                if (all.length > 1)
                  // (the row after it moves up under the finger with a bin of its own: docs/a-second-tap.md)
                  KeyedSubtree(
                    key: ValueKey(all.length),
                    child: IconButton(
                      key: ValueKey('menu-hours-remove:$code:$i'),
                      tooltip: 'Remove these hours',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        setOpenings(menu, [...all]..removeAt(i));
                        onChanged();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.only(top: 4), child: _saysOf(theme, 'menu-says:$code:$i', opening)),
        ],
        if (all.isNotEmpty)
          _left(
            TextButton.icon(
              key: ValueKey('menu-hours-add:$code'),
              icon: const Icon(Icons.add),
              label: const Text('Add other hours'),
              onPressed: () {
                setOpenings(menu, [...all, newOpening(all)]);
                onChanged();
              },
            ),
          ),
        if (all.isEmpty) _note(context, 'On the order screen all the time.', key: ValueKey('menu-says:$code')),
        if (datesWords(menu) case final dates?) _note(context, dates, key: ValueKey('menu-dates:$code')),
      ],
    );
  }

  /// The line under an opening time, in the colour of a mistake where its hours open nothing or not what was
  /// likely meant.
  Widget _saysOf(ThemeData theme, String name, Map<String, dynamic> opening) {
    final wrong = neverOpens(opening) != null || aroundMidnight(opening);
    return DefaultTextStyle.merge(
      style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.error),
      child: LineUnderBox(openingSays(opening), key: ValueKey(name), also: longestOpeningSays, mistake: wrong),
    );
  }
}
