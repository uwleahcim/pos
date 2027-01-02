part of '../menu_panel.dart';

/// The choices on a dish as chips, group by group: a tap picks one, the kitchen's words mark one ("No
/// peanuts"), and a chosen choice that is a dish shows the questions its defaults leave open in a block right
/// under it. A hold on a choice that is a dish opens that dish's own sheet, with every choice on it and a note
/// to the kitchen, as a hold on its menu tile would; a hold on any other choice opens its 86 box. The item sheet
/// and a dish's own sheet share it, so a dish inside a dish reads the same at every level.
class ChoicesEditor extends StatefulWidget {
  const ChoicesEditor({
    super.key,
    required this.api,
    required this.groups,
    required this.choices,
    required this.onChanged,
    required this.onMarked,
    this.kitchenNotes = const [],
    this.by,
  });

  final PosApi api;
  final List<GroupDetail> groups;

  /// Who is at the screen, by name: the 86 board says who marked what is held here.
  final String? by;

  /// Told when something held here was marked sold out or brought back ([EightySixDialog.onMarked]): whoever gave
  /// [groups] gives them again as they stand now ([marked]).
  final ValueChanged<Map<String, bool>> onMarked;

  /// The location's one-tap notes, for the sheet of a dish opened from here.
  final List<String> kitchenNotes;

  /// Edited in place; [onChanged] says when.
  final Choices choices;
  final VoidCallback onChanged;

  @override
  State<ChoicesEditor> createState() => _ChoicesEditorState();
}

class _ChoicesEditorState extends State<ChoicesEditor> {
  String? _armed; // No, Extra, On the side or Light, waiting for the choice it is about

  // the menus as they were read last: what a hold can mark. Looked up once, so that the words under the buttons are
  // the same for as long as the sheet is up
  late final _menus = widget.api.menusHeld()?.$2;

  /// A tap on a choice, on the dish or on a chosen dish one level down ([choices] is that level's).
  void _toggle(Choices choices, GroupDetail group, OptionDetail option) {
    setState(() {
      final current = choices.selections[group.groupId] ?? [];
      final chosen = current.contains(option.optionId);
      final armed = _armed;
      _armed = null;
      if (armed != null) {
        // "No peanuts": the word goes on this choice, which has to be on the line for it to mean anything.
        // The same word again takes it off and leaves the plain choice.
        // a full group takes no new choice, and a "no" in it cannot turn back into one more
        final full = !group.single && !choices.room(group) && (!chosen || choices.prefixes[option.optionId] == 'no');
        if (!full) {
          if (choices.prefixes[option.optionId] == armed) {
            choices.prefixes.remove(option.optionId);
            // without its "no", one that is sold out is not there to be had
            if (!option.available) choices.selections[group.groupId] = [...current]..remove(option.optionId);
          } else {
            choices.prefixes[option.optionId] = armed;
          }
          if (!chosen) {
            choices.selections[group.groupId] = group.single ? [option.optionId] : [...current, option.optionId];
          }
        }
      } else if (group.single) {
        choices.selections[group.groupId] = chosen && !group.required ? [] : [option.optionId];
      } else if (chosen && group.allowQuantity && option.available) {
        // several of the same choice: a tap on a chosen one adds another; its minus takes one off
        choices.addOne(group, option);
      } else if (chosen) {
        choices.selections[group.groupId] = [...current]..remove(option.optionId);
      } else if (choices.room(group)) {
        choices.selections[group.groupId] = [...current, option.optionId];
      }
      // a word or a count only means something on a choice that is on the line
      choices.settle(group);
      final kept = choices.selections[group.groupId] ?? const <String>[];
      // a dish chosen as a choice comes with its own defaults; what they leave open is asked right under it
      if (option.groups.isNotEmpty && kept.contains(option.optionId) && !choices.nested.containsKey(option.optionId)) {
        fillDefaults(option.groups, choices.inside(option.optionId));
      }
    });
    widget.onChanged();
  }

  /// What a hold on a choice opens: the sheet of a dish that can be sold, else the 86 box where there is one to open.
  VoidCallback? _hold(Choices choices, GroupDetail group, OptionDetail option) {
    if (option.isDish && option.available) return () => _openDish(choices, group, option);
    return (_menus?.marks(option) ?? false) ? () => _eightySix(option) : null;
  }

  Future<void> _eightySix(OptionDetail option) =>
      eightySixChoice(context, widget.api, option, by: widget.by, onMarked: widget.onMarked);

  /// A hold on a choice that is a dish: its own sheet. Done takes the choices made there and chooses the dish.
  Future<void> _openDish(Choices choices, GroupDetail group, OptionDetail option) async {
    final inside = await showDialog<Choices>(
      context: context,
      builder: (_) => DishChoicesSheet(
        api: widget.api,
        option: option,
        initial: choices.nested[option.optionId],
        kitchenNotes: widget.kitchenNotes,
        by: widget.by,
        onMarked: widget.onMarked,
        onEightySix: (_menus?.marks(option) ?? false) ? () => _eightySix(option) : null,
      ),
    );
    if (inside == null || !mounted) return;
    setState(() {
      choices.nested[option.optionId] = inside;
      choices.take(group, option.optionId);
    });
    widget.onChanged();
  }

  /// What a choice's button reads: how many of it and its word in front of its name. Its price is the
  /// button's badge ([_optionPrice]).
  String _optionLabel(Choices choices, OptionDetail o) {
    final mark = choices.prefixes[o.optionId];
    final n = choices.qty(o.optionId);
    final word = mark == null ? o.name : '${instructions[mark]} ${o.name}';
    return n > 1 ? '${n}x $word' : word;
  }

  /// The badge on a choice's button: what one of it adds with the word it carries, so "Extra" on the shrimp
  /// shows the shrimp charged again. None on a free choice and on one marked "no" (the backend charges
  /// nothing for a choice left off).
  String? _optionPrice(Choices choices, GroupDetail g, OptionDetail o) {
    final price = choiceCents(g, o, choices.prefixes[o.optionId]);
    return price == 0 ? null : '+${money(price)}';
  }

  /// One fewer of a choice in a group that takes several: the minus on its chip.
  void _removeOne(Choices choices, GroupDetail group, OptionDetail option) {
    setState(() {
      choices.removeOne(group, option.optionId);
      choices.settle(group);
    });
    widget.onChanged();
  }

  /// The dish behind a choice was changed: a choice on it differs from its defaults, or it carries a note.
  bool _changed(Choices choices, OptionDetail o) {
    final inside = choices.nested[o.optionId];
    if (inside == null) return false;
    return (inside.notes?.isNotEmpty ?? false) || pickedModifiers(o.groups, inside).isNotEmpty;
  }

  /// A dish's groups as chips; under each chosen choice that is a dish, the questions its defaults leave
  /// open in a block one step in, so a roll's sauce is asked right under the roll. The rest of that dish is a
  /// hold away.
  List<Widget> _groupBlocks(
    ThemeData theme,
    ColorScheme scheme,
    List<GroupDetail> groups,
    Choices choices,
    int depth,
  ) => [
    for (final g in groups) ...[
      Text(
        // a group that needs several shows how many it has, as the tray does: "Platter (6/6)"
        g.minSelect > 1
            ? '${g.name} (${choices.taken(g.groupId)}/${g.minSelect})'
            : (g.required ? '${g.name} (required)' : g.name),
        style: theme.textTheme.titleSmall?.copyWith(color: g.required ? scheme.primary : scheme.onSurface),
      ),
      if (g.allowQuantity)
        Text(
          'Tap again for one more, the minus for one fewer.',
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      const SizedBox(height: 6),
      ChoiceGrid(
        children: [
          for (final o in g.options)
            ChoiceTile(
              key: ValueKey('choice:${o.optionId}@$depth'),
              groupLabel: g.name,
              name: _optionLabel(choices, o),
              priceLabel: _optionPrice(choices, g, o),
              // (a choice left off is as good as one there is: "No brown rice" asks the kitchen for nothing)
              available: o.available || choices.prefixes[o.optionId] == 'no',
              selected: choices.picked(g.groupId, o.optionId),
              taps: o.available || _armed == 'no' || (_armed == null && choices.picked(g.groupId, o.optionId)),
              dish: o.isDish,
              changed: o.isDish && _changed(choices, o),
              onTap: () => _toggle(choices, g, o),
              onLongPress: _hold(choices, g, o),
              onRemove: g.allowQuantity && choices.picked(g.groupId, o.optionId)
                  ? () => _removeOne(choices, g, o)
                  : null,
            ),
        ],
      ),
      const SizedBox(height: 14),
      for (final o in g.options)
        if (choices.picked(g.groupId, o.optionId) && openGroups(o).isNotEmpty)
          Container(
            key: ValueKey('inside:${o.optionId}'),
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: scheme.outlineVariant, width: 2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ..._groupBlocks(theme, scheme, openGroups(o), choices.inside(o.optionId), depth + 1),
              ],
            ),
          ),
    ],
  ];

  /// One tap for the kitchen's usual words. A word waits for the next choice tapped, then goes on it.
  Widget _instructionRow(ThemeData theme, ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: code, value: word) in instructions.entries)
              ChoiceChip(
                key: ValueKey('instruction:$code'),
                label: Text(word),
                selected: _armed == code,
                onSelected: (on) => setState(() => _armed = on ? code : null),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _armed != null
              ? 'Now tap the choice to mark “${instructions[_armed]}”.'
              : (_menus?.choices.isNotEmpty ?? false)
              ? 'To mark a choice, tap a word and then the choice. Hold a choice to 86 it, or a dish to open it.'
              : 'To mark a choice, tap a word and then the choice. Hold a dish to open it.',
          style: theme.textTheme.bodySmall?.copyWith(color: _armed == null ? scheme.onSurfaceVariant : scheme.primary),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.groups.isNotEmpty) _instructionRow(theme, scheme),
        ..._groupBlocks(theme, scheme, widget.groups, widget.choices, 0),
      ],
    );
  }
}

/// A sheet that is up while another screen marks something sold out, or brings it back: it hears of it as the menu
/// behind it does, and its sizes and choices stand as they are then. (What is held on the sheet itself it is told by
/// the 86 box, [EightySixDialog.onMarked].)
mixin _HearsMarks<S extends StatefulWidget> on State<S> {
  PosApi get _hub;

  /// Has the sheet as it stands now that of what it asks some can be sold and some cannot ([onSale], by the id of a
  /// size or a choice).
  void _stand(Map<String, bool> onSale);

  late final StreamSubscription<LiveChange> _live;

  @override
  void initState() {
    super.initState();
    _live = _hub.live.changes.listen((change) {
      if (change.menu) unawaited(_hear());
    });
  }

  Future<void> _hear() async {
    try {
      final (_, menus) = await _hub.menus();
      if (mounted) _stand(menus.onSale);
    } on ApiException {
      // nothing answers, and no menu is saved: the hub says it when the dish goes on the check
    }
  }

  @override
  void dispose() {
    unawaited(_live.cancel());
    super.dispose();
  }
}

/// A dish chosen as a choice on another dish, opened on its own by a hold: every choice on it, as its own
/// sheet shows them, and a note to the kitchen that prints with it. Done hands the choices back, and the dish
/// is chosen with them; Cancel changes nothing.
class DishChoicesSheet extends StatefulWidget {
  const DishChoicesSheet({
    super.key,
    required this.api,
    required this.option,
    this.initial,
    this.kitchenNotes = const [],
    this.by,
    this.onMarked,
    this.onEightySix,
  });

  final PosApi api;
  final OptionDetail option;

  /// The choices already on the dish, when it was chosen before.
  final Choices? initial;

  /// The location's one-tap notes: the buttons over this dish's note.
  final List<String> kitchenNotes;

  /// Who is at the screen, and who is told what was marked here: see [ChoicesEditor].
  final String? by;
  final ValueChanged<Map<String, bool>>? onMarked;

  /// 86 the dish itself, as its own sheet does ([ItemSheet.onEightySix]).
  final VoidCallback? onEightySix;

  @override
  State<DishChoicesSheet> createState() => _DishChoicesSheetState();
}

class _DishChoicesSheetState extends State<DishChoicesSheet> with _HearsMarks {
  @override
  PosApi get _hub => widget.api;

  late List<GroupDetail> _groups = widget.option.groups;
  late final Choices _choices = _start();
  late final _note = TextEditingController(text: widget.initial?.notes ?? '');

  /// The choices as they stand, or the dish's defaults when it has not been chosen yet.
  Choices _start() {
    final initial = widget.initial;
    if (initial != null && initial.selections.isNotEmpty) return initial.copyChoices();
    return defaultChoices(widget.option.groups)..notes = initial?.notes;
  }

  @override
  void _stand(Map<String, bool> onSale) => setState(() => _groups = marked(_groups, onSale));

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = widget.option;
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(option.name),
      content: SizedBox(
        width: 490,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChoicesEditor(
                api: widget.api,
                groups: _groups,
                choices: _choices,
                kitchenNotes: widget.kitchenNotes,
                by: widget.by,
                onChanged: () => setState(() {}),
                onMarked: (marks) {
                  if (mounted) _stand(marks);
                  widget.onMarked?.call(marks);
                },
              ),
              KitchenNoteChips(notes: widget.kitchenNotes, controller: _note),
              TextField(
                key: const ValueKey('dish-note'),
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Note to the kitchen',
                  prefixIcon: Icon(Icons.edit_note_outlined),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.onEightySix != null) _EightySixButton(option.name, widget.onEightySix!),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: choicesComplete(_groups, _choices)
              ? () {
                  final note = _note.text.trim();
                  Navigator.of(context).pop(_choices..notes = note.isEmpty ? null : note);
                }
              : null,
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// The location's one-tap notes to the kitchen (docs/kitchen-notes.md), a button each, over the box a dish's
/// note is typed in. A tap puts the words in the note, after what is there; another tap takes them out. What
/// was typed around them stays, and the box shows the note as the kitchen will read it.
class KitchenNoteChips extends StatelessWidget {
  const KitchenNoteChips({super.key, required this.notes, required this.controller});

  final List<String> notes;
  final TextEditingController controller;

  void _tap(String note) {
    final text = toggleNote(controller.text, note);
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListenableBuilder(
        listenable: controller,
        // Close together, so six notes are two rows on a phone and the note under them stays in view.
        builder: (context, _) => Wrap(
          spacing: 6,
          children: [
            for (final note in notes)
              FilterChip(
                key: ValueKey('kitchen-note:$note'),
                label: Text(note),
                labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                visualDensity: VisualDensity.compact,
                showCheckmark: false, // the chips keep their places as they are tapped
                selected: hasNote(controller.text, note),
                onSelected: (_) => _tap(note),
              ),
          ],
        ),
      ),
    );
  }
}
