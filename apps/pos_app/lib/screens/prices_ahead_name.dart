import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../prices_ahead.dart';

/// A name for prices kept for a day (docs/prices-ahead.md, "A name for a holiday's prices"): what the
/// screen of what waits says of one, the box a name is typed in, and the small box that names a set that
/// is kept already. The hub keeps the name and says it with the set; a name is a label, and nothing here
/// touches a price or a day.

/// What the box of a name says before anything is typed in it, and the example it shows once it is.
const pricesNameLabel = 'Name (optional)';
const pricesNameHint = "New Year's Eve";

/// What the button under an open set says, and the box it opens is headed with.
const pricesNameButton = 'Name';
const pricesNameTitle = 'Name these prices';

/// What the box says over the name.
const pricesNameHow =
    'The name is said beside the days wherever these prices are listed, and on their paper. It changes no '
    'price and no day.';

/// What it says as well of prices kept with a last day, and of the prices that come back after such days.
const pricesNameShared = 'Prices that come back after a last day share the name of the prices they end.';

/// "These prices are now called New Year's Eve." What is said once a set was named.
String pricesNamedSaid(String name) => 'These prices are now called $name.';

/// What is said once the name of a set was taken away.
const pricesNoNameSaid = 'These prices have no name now.';

/// What a hub from before names is said to need, where a set was to be named.
const pricesNameOldHub = 'This hub cannot name prices yet. Update the hub.';

/// What the box is headed with that says a hub from before names kept none.
const pricesNoNameKept = 'No name was kept';

/// "3 new prices wait for Thursday, December 31, without the name: ..." What is said once prices were
/// kept with a name by a hub from before names, which kept them without.
String keptNoNameSaid(int count, String day) =>
    '$count ${count == 1 ? 'new price waits' : 'new prices wait'} for $day, without the name: this hub cannot '
    'name prices yet. Update the hub, then name them here.';

/// What is added where such a hub kept neither the last day nor the name.
const pricesNameNotEither = 'The name was not kept either.';

/// The heading of a set: [words], its days, with its [name] before them where it has one. Name and days
/// share the line where both fit it, "New Year's Eve · Starts Thursday, December 31" ([namedWords]); where
/// they do not, as on a phone, the name stands on a line of its own over the days, so that no day is broken
/// in two. A set with no name is headed with its days alone, as it always was. [wordsKey] is the key of the
/// line that says the days (and, on one line, the name before them), [nameKey] of a name on its own line.
class NamedHeading extends StatelessWidget {
  const NamedHeading({
    super.key,
    required this.name,
    required this.words,
    required this.wordsKey,
    required this.nameKey,
    this.style,
  });

  final String name;
  final String words;
  final Key wordsKey;
  final Key nameKey;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (name.isEmpty) return Text(words, key: wordsKey, style: style);
    final one = namedWords(name, words);
    return LayoutBuilder(
      builder: (context, box) {
        // (measured as the line would be drawn: in its style, at the size of type the device is set to)
        final line = TextPainter(
          text: TextSpan(text: one, style: DefaultTextStyle.of(context).style.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits = line.width <= box.maxWidth;
        line.dispose();
        if (fits) return Text(one, key: wordsKey, style: style);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, key: nameKey, style: style),
            Text(words, key: wordsKey, style: style),
          ],
        );
      },
    );
  }
}

/// The box a name is typed in: as the box of new prices has it, the box a set is kept again in, and the
/// box that names a set. It takes [pricesNameMost] letters and no more, so nothing typed is ever refused
/// for its length, and it is as tall whatever stands in it.
class PricesNameField extends StatelessWidget {
  const PricesNameField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    autofocus: autofocus,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    inputFormatters: [LengthLimitingTextInputFormatter(pricesNameMost)],
    decoration: const InputDecoration(
      labelText: pricesNameLabel,
      hintText: pricesNameHint,
      isDense: true,
      border: OutlineInputBorder(),
    ),
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}

/// Asks what [set] is to be called, in a box with the name it has to type over: the name typed, as the
/// hub would keep it ([nameTyped]); empty for no name; none where the box was closed.
Future<String?> askPricesName(BuildContext context, {required PricesAheadSet set}) => showDialog<String>(
  context: context,
  builder: (context) => _NameBox(has: set.name, shared: set.last != null || set.comesBack),
);

/// The box a set is named in: the name it has, to type over, "No name" to take it away, and Save. Nothing
/// in it moves while a name is typed: the words are the same whatever stands in the box.
class _NameBox extends StatefulWidget {
  const _NameBox({required this.has, required this.shared});

  /// The name the set has; empty for none.
  final String has;

  /// The set shares its name with another: prices kept with a last day, or the prices that come back.
  final bool shared;

  @override
  State<_NameBox> createState() => _NameBoxState();
}

class _NameBoxState extends State<_NameBox> {
  // (the name it has is picked whole from the start, to type over: a box that has the keyboard as it
  // comes up is not told it was entered)
  late final _box = TextEditingController(text: widget.has)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.has.length);

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  String get _typed => nameTyped(_box.text);

  void _done() {
    final typed = _typed;
    if (typed == widget.has) return;
    Navigator.of(context).pop(typed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('prices-name-box'),
      title: const Text(pricesNameTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.shared ? '$pricesNameHow $pricesNameShared' : pricesNameHow,
                key: const ValueKey('prices-name-says'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              PricesNameField(
                key: const ValueKey('prices-name-field'),
                controller: _box,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _done(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        // (off for a set that has none: there is no name to take away)
        TextButton(
          key: const ValueKey('prices-name-none'),
          onPressed: widget.has.isEmpty ? null : () => Navigator.of(context).pop(''),
          child: const Text('No name'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('prices-name-save'),
          onPressed: _typed == widget.has ? null : _done,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
