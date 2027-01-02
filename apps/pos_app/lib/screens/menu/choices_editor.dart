part of '../menu_panel.dart';

/// The choices on a dish as chips, group by group: a tap picks one, the kitchen's words mark one ("No
/// peanuts"), and a chosen choice that is a dish shows the questions its defaults leave open in a block right
/// under it. A hold on a choice that is a dish opens that dish's own sheet, with every choice on it and a note
/// to the kitchen, as a hold on its menu tile would. The item sheet and a dish's own sheet share it, so a dish
/// inside a dish reads the same at every level.
class ChoicesEditor extends StatefulWidget {
  const ChoicesEditor({
    super.key,
    required this.groups,
    required this.choices,
    required this.onChanged,
    this.kitchenNotes = const [],
  });

  final List<GroupDetail> groups;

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

  /// A tap on a choice, on the dish or on a chosen dish one level down ([choices] is that level's).
  void _toggle(Choices choices, GroupDetail group, OptionDetail option) {
    setState(() {
      final armed = _armed;
      _armed = null;
      if (armed == null) {
        choices.tap(group, option);
      } else {
        choices.mark(group, option, armed);
      }
    });
    widget.onChanged();
  }

  /// A hold on a choice that is a dish: its own sheet. Done takes the choices made there and chooses the dish.
  Future<void> _openDish(Choices choices, GroupDetail group, OptionDetail option) async {
    final inside = await showDialog<Choices>(
      context: context,
      builder: (_) =>
          DishChoicesSheet(option: option, initial: choices.nested[option.optionId], kitchenNotes: widget.kitchenNotes),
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
    setState(() => choices.removeOne(group, option.optionId));
    widget.onChanged();
  }

  /// Whether there is a minus on [o]: on what the group takes several of, once it is on the line. Not on what the dish
  /// comes with and has been left off: there is no fewer than none, and a tap brings it back.
  bool _hasFewer(Choices choices, GroupDetail g, OptionDetail o) =>
      g.allowQuantity &&
      o.available &&
      choices.picked(g.groupId, o.optionId) &&
      !(o.isDefault && choices.prefixes[o.optionId] == 'no');

  /// The dish behind a choice was changed: a choice on it differs from its defaults, or it carries a note. Not one
  /// that was left off: nothing on it goes anywhere.
  bool _changed(Choices choices, OptionDetail o) {
    final inside = choices.nested[o.optionId];
    if (inside == null || choices.prefixes[o.optionId] == 'no') return false;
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
        style: theme.textTheme.titleSmall,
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
              available: o.available,
              selected: choices.picked(g.groupId, o.optionId),
              counts: g.allowQuantity,
              dish: o.isDish,
              changed: o.isDish && _changed(choices, o),
              onTap: () => _toggle(choices, g, o),
              onLongPress: o.isDish ? () => _openDish(choices, g, o) : null,
              onRemove: _hasFewer(choices, g, o) ? () => _removeOne(choices, g, o) : null,
            ),
        ],
      ),
      const SizedBox(height: 14),
      for (final (o, _) in choices.dishes([g]))
        if (openGroups(o).isNotEmpty)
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
        // (close enough together that a phone has the four on one row)
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: code, value: word) in instructions.entries)
              ChoiceChip(
                key: ValueKey('instruction:$code'),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                label: Text(word),
                selected: _armed == code,
                onSelected: (on) => setState(() => _armed = on ? code : null),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _armed == null
              ? 'To mark a choice, tap a word and then the choice. Hold a dish to open it.'
              : 'Now tap the choice to mark “${instructions[_armed]}”.',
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

/// A dish chosen as a choice on another dish, opened on its own by a hold: every choice on it, as its own
/// sheet shows them, and a note to the kitchen that prints with it. Done hands the choices back, and the dish
/// is chosen with them; Cancel changes nothing. What Done still waits for stands over it, in view, as at the
/// foot of the dish's own sheet.
class DishChoicesSheet extends StatefulWidget {
  const DishChoicesSheet({super.key, required this.option, this.initial, this.kitchenNotes = const []});

  final OptionDetail option;

  /// The choices already on the dish, when it was chosen before.
  final Choices? initial;

  /// The location's one-tap notes: the buttons over this dish's note.
  final List<String> kitchenNotes;

  @override
  State<DishChoicesSheet> createState() => _DishChoicesSheetState();
}

class _DishChoicesSheetState extends State<DishChoicesSheet> {
  late final Choices _choices = _start();
  late final _note = TextEditingController(text: widget.initial?.notes ?? '');

  /// Whether something may be missing while this is open: only then is there room for the words that say what.
  late final bool _mayWait = _canWait(widget.option.groups, _choices);

  /// A question with one answer that has it keeps it: another choice takes its place, and none takes it back.
  static bool _canWait(List<GroupDetail> groups, Choices choices) => groups.any(
    (g) =>
        g.required && (!g.single || choices.units(g.groupId) < g.minSelect) ||
        g.options.any(
          (o) => o.groups.isNotEmpty && _canWait(o.groups, choices.nested[o.optionId] ?? defaultChoices(o.groups)),
        ),
  );

  /// The choices as they stand, or the dish's defaults when it has not been chosen yet.
  Choices _start() {
    final initial = widget.initial;
    if (initial != null && initial.selections.isNotEmpty) return initial.copyChoices();
    return defaultChoices(widget.option.groups)..notes = initial?.notes;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = widget.option;
    final missing = choicesMissing(option.groups, _choices);
    final all = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChoicesEditor(
          groups: option.groups,
          choices: _choices,
          kitchenNotes: widget.kitchenNotes,
          onChanged: () => setState(() {}),
        ),
        KitchenNoteChips(notes: widget.kitchenNotes, controller: _note),
        TextField(key: const ValueKey('dish-note'), controller: _note, decoration: _kitchenNote),
      ],
    );
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(option.name),
      content: SizedBox(
        width: 490,
        child: _mayWait
            ? FootInView(
                foot: SizedBox(
                  height: linesTall(context, 2, _WaitsFor.styleOf(context)),
                  child: _WaitsFor(missing, saidKey: const ValueKey('dish-waits-for')),
                ),
                child: all,
              )
            : SingleChildScrollView(child: all),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: missing.isEmpty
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

/// The box a dish's note to the kitchen is typed in. (Its label stands on its edge from the start: in the box, beside
/// the pencil, it is cut on a small phone.)
const _kitchenNote = InputDecoration(
  labelText: 'Note to the kitchen',
  floatingLabelBehavior: FloatingLabelBehavior.always,
  prefixIcon: Icon(Icons.edit_note_outlined),
  isDense: true,
);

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
