part of '../menu_editor.dart';

const _wordsSmallPrint =
    'A free option stays free, "No" always costs nothing, and a choice that is a dish is charged once whatever '
    'the word.';

/// What Extra, On the side and Light charge on a choice, for the whole location: each as times the option's
/// own price. An option group can charge otherwise, on its own page.
class WordsEditor extends StatelessWidget {
  const WordsEditor({super.key, required this.catalog, required this.onChanged});

  final MenuCatalog catalog;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final apart = [
      for (final g in catalog.groups())
        if (g['word_factors'] != null) nameOf(g),
    ];
    final charges = ReportCard(
      key: const ValueKey('part:words'),
      head: 14,
      children: [
        for (final word in pricedWords.keys)
          _FactorChips(
            id: 'words',
            word: word,
            value: catalog.locationFactor(word),
            onPicked: (factor) {
              catalog.setLocationFactor(word, factor!);
              onChanged();
            },
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(wordsLine(catalog), key: const ValueKey('words/line'), style: theme.textTheme.bodyMedium),
        ),
        const SizedBox(height: 8),
        Text(_wordsSmallPrint, style: theme.textTheme.bodySmall),
        if (apart.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Charging otherwise, set on the group: ${_listed(apart)}.',
              key: const ValueKey('words/apart'),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
    return EditorParts(
      lead: [
        _Title(
          pricedWords.values.join(', '),
          under:
              'What a choice costs with one of these words on it, as times the option\'s own price. '
              'It holds for every option group that does not say otherwise.',
        ),
      ],
      first: [charges],
    );
  }
}

/// The buttons for what one word charges. With [location] (on a group) a first button puts the group back on
/// the location's rule and says what that is.
class _FactorChips extends StatelessWidget {
  const _FactorChips({
    required this.id,
    required this.word,
    required this.value,
    required this.onPicked,
    this.location,
  });

  final String id; // what the keys start with: the group's key, or "words" for the location
  final String word;
  final double? value; // null on a group that follows the location
  final double? location;
  final ValueChanged<double?> onPicked;

  @override
  Widget build(BuildContext context) {
    final offered = {...factorChoices.keys, ?value}.toList()..sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(width: 96, child: Text(pricedWords[word]!, style: Theme.of(context).textTheme.titleSmall)),
          if (location != null)
            ChoiceChip(
              key: ValueKey('$id/word:$word:location'),
              label: Text('As the location (${factorName(location!)})'),
              selected: value == null,
              onSelected: (_) => onPicked(null),
            ),
          for (final factor in offered)
            ChoiceChip(
              key: ValueKey('$id/word:$word:${factorText(factor)}'),
              label: Text(factorName(factor)),
              selected: value == factor,
              onSelected: (_) => onPicked(factor),
            ),
        ],
      ),
    );
  }
}

/// What the words charge in a sentence or two, at the location or on the choices of one group: "Extra charges
/// the option twice. On the side and Light charge the option once."
String wordsLine(MenuCatalog catalog, [String? groupKey]) {
  final byFactor = <double, List<String>>{};
  for (final e in pricedWords.entries) {
    final factor = groupKey == null ? catalog.locationFactor(e.key) : catalog.factorIn(groupKey, e.key);
    byFactor.putIfAbsent(factor, () => []).add(e.value);
  }
  return [for (final e in byFactor.entries) '${_listed(e.value)} ${_charges(e.key, e.value.length > 1)}.'].join(' ');
}

String _charges(double factor, bool several) {
  final verb = several ? 'charge' : 'charges';
  if (factor == 0) return several ? 'cost nothing' : 'costs nothing';
  if (factor == 0.5) return "$verb half the option's price";
  if (factor == 1) return '$verb the option once';
  if (factor == 1.5) return '$verb the option one and a half times';
  if (factor == 2) return '$verb the option twice';
  return '$verb ${factorText(factor)} times the option';
}
