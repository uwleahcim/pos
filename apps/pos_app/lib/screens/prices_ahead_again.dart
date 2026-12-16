import 'package:material_ui/material_ui.dart';

import '../prices_ahead.dart';
import 'fold_away.dart';
import 'prices_ahead_last.dart';
import 'prices_ahead_name.dart';
import 'span_report.dart' show ReportLine;

/// Prices of a stretch of days, kept again (docs/prices-ahead.md, "Use holiday prices again"): under the
/// sets that wait, the screen lists the prices that were kept with a last day and whose days are over
/// ([PricesAhead.ran]), each to open to its prices and to keep again for new days.
///
/// The hub lists them and says every price against the menu as it stands; keeping one again asks it to
/// keep exactly the lines shown, for the days picked in a box here, as it keeps any prices for a day.
/// Nothing here reckons a price, and nothing is kept before Keep is pressed.

/// What the list of them is headed with, and the words under that.
const pricesRanTitle = 'Ended: keep again for new days';
const pricesRanHow =
    'Prices you kept with a last day, whose days are over. Open one to see what it would change on the menu '
    'of today, then keep it again for new days.';

/// What the button under an open one says, and the box it opens is headed with.
const pricesRanAgain = 'Keep again';
const pricesRanBoxTitle = 'Keep these prices again';

/// What the first button of the box says with no day picked, as the button of new prices does.
const pricesRanPickDay = 'Pick the day';

/// What the hub's refusal of a menu that was saved since the list was read is said as.
const pricesRanStale =
    'The menu was saved since this list was read, here or at another terminal. The list is read again: look '
    'at the prices, then keep them again.';

/// "Ran Thursday, December 31 to Friday, January 1", and "Ran Thursday, December 31" of one day: the days
/// a set ran, beside [now] (a day of another year says its year).
String ranWords(PricesAheadSet set, DateTime now) {
  final first = set.day, last = set.last;
  if (first == null) return 'Prices that ended';
  final from = startDayWords(first, now);
  return last == null || last == first ? 'Ran $from' : 'Ran $from to ${startDayWords(last, now)}';
}

/// "If kept again: 2 prices go up, 1 goes down", and of one of which nothing is left that there is nothing
/// to keep: what keeping a set again would do to the menu as it stands.
String againWords(PricesThatRan ran) => ran.set.count == 0
    ? 'Nothing to keep again: the menu has these prices already, or what they were for is gone'
    : 'If kept again: ${willWords(ran.set.up, ran.set.down)}';

/// "1 of its 3 prices is not listed: ..." What an open set says of the prices it had and that keeping it
/// again would not change; nothing where every one is listed, and where none is (its heading says so).
String goneWords(PricesThatRan ran) {
  final gone = ran.gone;
  if (gone == 0 || ran.set.count == 0) return '';
  return '$gone of its ${ran.of} prices ${gone == 1 ? 'is' : 'are'} not listed: the menu has '
      '${gone == 1 ? 'that price' : 'those prices'} already, or what ${gone == 1 ? 'it was' : 'they were'} for is '
      'gone from the menu.';
}

/// "For 2 days", "For 1 day": what the button of the last day says before the first day is picked, of a
/// set that ran so many days.
String forDaysWords(int days) => 'For $days ${days == 1 ? 'day' : 'days'}';

/// What the box says over its two buttons: how many prices are kept, and how the last day is set. Short,
/// so that the buttons under it are in reach on a phone.
String againBoxWords(PricesThatRan ran) {
  final count = ran.set.count;
  final many = count == 1 ? 'The 1 price listed is' : 'The $count prices listed are';
  final days = ran.days;
  final length = days == null
      ? ''
      : days == 1
      ? ' They ran 1 day: the last day is set to the day they start, and you can change it.'
      : ' They ran $days days: the last day is set as many days on, and you can change it.';
  return '$many kept for the days you pick.$length';
}

/// The days a set is kept again for: the day its prices start, and their last day or none; and what they
/// are to be called, which is the name the set has unless another was typed (empty: no name).
typedef DaysAgain = ({DateTime day, DateTime? last, String name});

/// Asks for the days [ran] is kept again for, in a box with the two buttons of the days of new prices;
/// none where the box was closed.
Future<DaysAgain?> askDaysAgain(BuildContext context, {required PricesThatRan ran, required DateTime Function() now}) =>
    showDialog<DaysAgain>(
      context: context,
      builder: (context) => _AgainBox(ran: ran, now: now),
    );

/// The list of the sets that ran, under the sets that wait: what it is, and a row for each. A row opens
/// to its two buttons and its prices, as a set that waits does; its prices are read, not changed, and its
/// name is the one thing of it that can be.
class PricesRanSection extends StatelessWidget {
  const PricesRanSection({
    super.key,
    required this.ran,
    required this.open,
    required this.onToggle,
    required this.onAgain,
    required this.onName,
    required this.now,
    this.busy,
    this.naming = const {},
    this.off = false,
  });

  final List<PricesThatRan> ran;

  /// The sets that are open, by the hub's number for each.
  final Set<int> open;
  final ValueChanged<int> onToggle;
  final ValueChanged<PricesThatRan> onAgain;

  /// A set is to be named, named anew or left with no name: asked for in a box by whoever lists them.
  final ValueChanged<PricesAheadSet> onName;
  final DateTime now;

  /// The set that is being kept again: the wheel turns on its button.
  final int? busy;

  /// The sets the hub is being asked to name: the wheel turns on the button of each.
  final Set<int> naming;

  /// Something is being kept: no button here is pressed meanwhile.
  final bool off;

  /// How far the lines under a set stand in: under its words, clear of its arrow.
  static const _in = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      key: const ValueKey('prices-ran'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 2),
          child: Text(pricesRanTitle, key: const ValueKey('prices-ran-title'), style: theme.textTheme.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(pricesRanHow, key: const ValueKey('prices-ran-how'), style: small),
        ),
        for (final (index, one) in ran.indexed) ..._set(context, one, first: index == 0),
      ],
    );
  }

  List<Widget> _set(BuildContext context, PricesThatRan one, {required bool first}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final set = one.set;
    final id = set.id;
    final isOpen = open.contains(id);
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final keeping = busy == id, named = naming.contains(id);
    final gone = goneWords(one);
    return [
      if (!first) const Divider(height: 1),
      InkWell(
        key: ValueKey('prices-ran-row:$id'),
        onTap: () => onToggle(id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                FoldArrow(out: isOpen, size: 20, color: scheme.primary, semanticLabel: isOpen ? 'Close' : 'Its prices'),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NamedHeading(
                        name: set.name,
                        words: ranWords(set, now),
                        wordsKey: ValueKey('prices-ran-when:$id'),
                        nameKey: ValueKey('prices-ran-called:$id'),
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        [keptWords(set.by, set.savedAt, now), againWords(one)].join(' · '),
                        key: ValueKey('prices-ran-says:$id'),
                        style: small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (isOpen) ...[
        Padding(
          key: ValueKey('prices-ran-acts:$id'),
          padding: const EdgeInsets.fromLTRB(_in, 0, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              // (while one is asked for, the wheel turns where its sign was: the button is as wide)
              FilledButton.tonalIcon(
                key: ValueKey('prices-ran-again:$id'),
                onPressed: off || named || set.count == 0 ? null : () => onAgain(one),
                icon: keeping
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.replay, size: 18),
                label: const Text(pricesRanAgain),
              ),
              OutlinedButton.icon(
                key: ValueKey('prices-ran-name:$id'),
                onPressed: off || named ? null : () => onName(set),
                icon: named
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.label_outline, size: 18),
                label: const Text(pricesNameButton),
              ),
            ],
          ),
        ),
        if (gone.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_in, 0, 16, 0),
            child: Text(gone, key: ValueKey('prices-ran-gone:$id'), style: small),
          ),
        for (final (category, sizes) in set.byCategory) ...[
          _title(context, category ?? 'Dishes'),
          for (final size in sizes) _price(size.what, size.prices),
        ],
        for (final (group, options) in set.byGroup) ...[
          _title(context, group == null ? 'Options' : 'Options: $group'),
          for (final option in options) _price(option.option, option.prices),
        ],
        // (the last price does not stand on the line between this set and the next)
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _title(BuildContext context, String words) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_in, 10, 16, 2),
      child: Text(
        words.toUpperCase(),
        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, letterSpacing: 0.6),
      ),
    );
  }

  Widget _price(String what, String prices) =>
      Padding(padding: const EdgeInsets.fromLTRB(_in, 0, 16, 0), child: ReportLine(what, prices));
}

/// The box a set is kept again in: what is kept, the day its prices start and their last day, each on a
/// button as in the box of new prices, the box of their name with the name the set has in it, and Keep.
/// Nothing in it moves: the words are the same whatever is picked, each button is as wide as the box
/// whatever day it says, and the box of the name is as tall whatever stands in it.
///
/// The last day follows the first: as the first day is picked, the last is set as many days on as the set
/// ran (or as were picked here since), and "No last day" keeps the prices until somebody changes them.
class _AgainBox extends StatefulWidget {
  const _AgainBox({required this.ran, required this.now});

  final PricesThatRan ran;
  final DateTime Function() now;

  @override
  State<_AgainBox> createState() => _AgainBoxState();
}

class _AgainBoxState extends State<_AgainBox> {
  DateTime? _day;
  DateTime? _last;

  /// What the prices are to be called: the name they ran under, to keep, type over or take out.
  late final _name = TextEditingController(text: widget.ran.set.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// How many days after the first the last day is; none for prices kept with no last day.
  late int? _on = widget.ran.days == null ? null : widget.ran.days! - 1;

  DateTime get _now => widget.now();

  /// The last day of prices that start on [day] and run [_on] days more: no later than a day can be.
  DateTime? _lastOf(DateTime day) {
    final on = _on;
    if (on == null) return null;
    final last = DateTime(day.year, day.month, day.day + on), latest = lastStartDay(_now);
    return last.isAfter(latest) ? latest : last;
  }

  Future<void> _pickDay() async {
    final now = _now;
    final first = firstStartDay(now), latest = lastStartDay(now);
    final was = _day;
    final picked = await showDatePicker(
      context: context,
      initialDate: was == null || was.isBefore(first) || was.isAfter(latest) ? first : was,
      firstDate: first,
      lastDate: latest,
      currentDate: DateTime(now.year, now.month, now.day),
      helpText: 'These prices start on',
    );
    if (picked == null || !mounted) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      _day = day;
      _last = _lastOf(day);
    });
  }

  Future<void> _pickLast() async {
    final day = _day;
    if (day == null) return;
    final was = _last;
    if (was != null) {
      final asked = await askLastDay(context, last: was, now: _now);
      if (asked == null || !mounted) return;
      if (asked == LastDayAsked.none) {
        setState(() {
          _last = null;
          _on = null;
        });
        return;
      }
    }
    final picked = await pickLastDay(context, first: day, latest: lastStartDay(_now), now: _now, was: was);
    if (picked == null || !mounted) return;
    setState(() {
      _last = picked;
      _on = daysBetween(day, picked);
    });
  }

  @override
  Widget build(BuildContext context) {
    final day = _day, last = _last, on = _on;
    return AlertDialog(
      key: const ValueKey('prices-ran-box'),
      title: const Text(pricesRanBoxTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(againBoxWords(widget.ran), key: const ValueKey('prices-ran-box-says')),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('prices-ran-day'),
                onPressed: _pickDay,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(
                  day == null ? pricesRanPickDay : startDayShort(day, _now),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              // (off until the day they start is picked: the last day is that day or one after it)
              OutlinedButton.icon(
                key: const ValueKey('prices-ran-last'),
                onPressed: day == null ? null : _pickLast,
                icon: const Icon(Icons.event_repeat_outlined, size: 18),
                label: Text(
                  last != null
                      ? lastDayButtonWords(last, _now)
                      : day == null && on != null
                      ? forDaysWords(on + 1)
                      : pricesAheadNoLast,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 12),
              PricesNameField(key: const ValueKey('prices-ran-name'), controller: _name),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('prices-ran-keep'),
          onPressed: day == null
              ? null
              : () => Navigator.of(context).pop((day: day, last: last, name: nameTyped(_name.text))),
          child: const Text('Keep'),
        ),
      ],
    );
  }
}
