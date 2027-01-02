import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../day_report.dart' show dollars;
import '../sales_report.dart';
import 'expressive.dart';
import 'grow_in.dart';
import 'not_read.dart';
import 'say.dart';
import 'theme.dart';
import 'unbroken_text.dart';
import 'words_room.dart';

/// What the reports over a span of days share (Sales, Dishes sold): the buttons that pick the days, the
/// calendar for other days, the lines that name the days and the days they are held beside, what the
/// screen says while the hub adds up, or when it cannot, and the row every figure is written in. Each
/// widget's keys begin with the screen's own [prefix] ("sales", "dishes").

/// What some dishes left after their cost in the days before ([was]) and how far that is from what they leave
/// now ([now]), for the quieter line under a figure (docs/cost-per-dish.md). Nothing where either is not
/// known, and no "$0.00 before" where the days before left nothing: "nothing before" says it.
({String before, Change? change}) leftBeside(FoodCost? now, FoodCost? was) {
  if (now == null || was == null) return (before: '', change: null);
  final change = changeWords(now.leftMoney, was.leftMoney);
  final said = change.words.isEmpty || change.words == 'nothing before' ? '' : '${dollars(was.left)} before';
  return (before: said, change: change);
}

/// Asks which days to add up; null when the calendar was closed without any.
typedef PickSpan = Future<DateTimeRange?> Function(BuildContext context, DateTimeRange? from);

/// The device's own calendar.
Future<DateTimeRange?> deviceSpan(BuildContext context, DateTimeRange? from) {
  final now = DateTime.now();
  return showDateRangePicker(
    context: context,
    initialDateRange: from,
    firstDate: DateTime(now.year - 2, now.month, now.day),
    lastDate: DateTime(now.year, now.month, now.day + 60), // an order can be rung for a day to come
    helpText: 'The days to add up',
    saveText: 'Read',
    builder: wholeWindow,
  );
}

/// Other days asked through [pickSpan]: null when none were picked, or more than [maxDays], which a snack
/// bar says (keyed "[prefix]-too-long").
Future<DateTimeRange?> askOtherDays(
  BuildContext context,
  PickSpan pickSpan,
  DateTimeRange? from, {
  required int maxDays,
  required String prefix,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final picked = await pickSpan(context, from);
  if (picked == null) return null;
  final days = calendarDays(picked.start, picked.end);
  if (days > maxDays) {
    messenger.say(
      SnackBar(
        key: ValueKey('$prefix-too-long'),
        content: Text('At most $maxDays days at a time: that was $days. Pick fewer days.'),
      ),
    );
    return null;
  }
  return picked;
}

/// "Mon, Nov 9 to Sun, Nov 15, 2026", or the whole date of a single day.
String spanDays(BuildContext context, DateTime first, DateTime last, {bool whole = true}) {
  final local = MaterialLocalizations.of(context);
  if (DateUtils.isSameDay(first, last)) return whole ? local.formatFullDate(first) : local.formatMediumDate(first);
  final year = whole ? ', ${last.year}' : '';
  return '${local.formatMediumDate(first)} to ${local.formatMediumDate(last)}$year';
}

/// What to say when the hub did not give a report; [what] names it ("the sales report"). Its words are for the
/// middle of the page ([SpanError]); of something that was pressed, [Unread.why] is said at the foot.
Unread reportError(ApiException err, String what) => unread(
  err,
  '${what[0].toUpperCase()}${what.substring(1)}',
  hour: 'Location',
  older: 'This hub is older than $what. Update the hub to see it here.',
);

/// Today, Yesterday, 7 days, 4 weeks, and other days from the calendar.
class SpanChips extends StatelessWidget {
  const SpanChips({
    super.key,
    required this.prefix,
    required this.choice,
    required this.other,
    required this.onPick,
    required this.onOther,
  });

  final String prefix;
  final SalesChoice choice;

  /// The days last picked on the calendar.
  final DateTimeRange? other;
  final ValueChanged<SalesChoice> onPick;
  final VoidCallback onOther;

  String _otherLabel(BuildContext context) {
    final other = this.other;
    if (choice != SalesChoice.other || other == null) return 'Other days';
    final local = MaterialLocalizations.of(context);
    final first = local.formatShortMonthDay(other.start);
    return DateUtils.isSameDay(other.start, other.end) ? first : '$first to ${local.formatShortMonthDay(other.end)}';
  }

  @override
  Widget build(BuildContext context) {
    Widget chip(SalesChoice one, String key, String label) => ChoiceChip(
      key: ValueKey('$prefix:$key'),
      label: Text(label),
      selected: choice == one,
      onSelected: (_) => onPick(one),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            chip(SalesChoice.today, 'today', 'Today'),
            chip(SalesChoice.yesterday, 'yesterday', 'Yesterday'),
            chip(SalesChoice.week, 'week', '7 days'),
            chip(SalesChoice.fourWeeks, 'four-weeks', '4 weeks'),
            ChoiceChip(
              key: ValueKey('$prefix:other'),
              avatar: const Icon(Icons.date_range_outlined, size: 18),
              label: Text(_otherLabel(context)),
              selected: choice == SalesChoice.other,
              onSelected: (_) => onOther(),
            ),
          ],
        ),
      ),
    );
  }
}

/// The lines that head a report: its days, the days it is held beside, and that a day is still running.
class SpanHeading extends StatelessWidget {
  const SpanHeading({
    super.key,
    required this.prefix,
    required this.first,
    required this.last,
    required this.beforeFirst,
    required this.beforeLast,
    required this.running,
    required this.nowMs,
  });

  final String prefix;
  final DateTime first;
  final DateTime last;
  final DateTime beforeFirst;
  final DateTime beforeLast;
  final bool running;
  final int nowMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final days = calendarDays(first, last);
    final many = days > 1;
    final weeks = (days + 6) ~/ 7;
    final read = clockTime(nowMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UnbrokenText(spanDays(context, first, last), key: ValueKey('$prefix-days'), style: theme.textTheme.titleMedium),
        UnbrokenText(
          'Beside the same ${many ? 'days' : 'day'} ${weeks == 1 ? 'a week' : '$weeks weeks'} before: '
          '${spanDays(context, beforeFirst, beforeLast, whole: false)}.',
          key: ValueKey('$prefix-beside'),
          style: small,
        ),
        if (running)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: UnbrokenText(
              '${many ? 'The last day' : 'The day'} is still running: read at $read. '
              'Its figures will still move.',
              key: ValueKey('$prefix-running'),
              style: small,
            ),
          ),
      ],
    );
  }
}

/// While the hub adds up; [many] days can take it some seconds the first time.
class SpanReading extends StatelessWidget {
  const SpanReading({super.key, required this.prefix, required this.many});

  final String prefix;
  final bool many;

  @override
  Widget build(BuildContext context) => Center(
    // scrolls where a small phone with large text leaves it less room than it takes
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: OnceItLasts(
        child: Column(
          key: ValueKey('$prefix-reading'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const ExpressiveLoadingIndicator(),
            const SizedBox(height: 16),
            const Text('Adding up the days'),
            if (many)
              Text(
                'Many days can take some seconds the first time.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    ),
  );
}

/// The hub gave no report: why, and a way to ask again.
class SpanError extends StatelessWidget {
  const SpanError({super.key, required this.prefix, required this.why, required this.onRetry});

  final String prefix;
  final Unread why;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => NotRead.because(why, wordsKey: ValueKey('$prefix-error'), onAgain: onRetry);
}

/// The ink of the words that say which way a figure went, on a quieter line ([ReportLine.change], and a
/// line of words that is no row: the food cost on Today): the green of good news where it went the better
/// way, the red of trouble where it went the worse. [up] is the way it went; [lessIsBetter] where up is the
/// worse way (a food cost).
Color movedInk(BuildContext context, {required bool up, bool lessIsBetter = false}) =>
    up != lessIsBetter ? goodInk(context) : Theme.of(context).colorScheme.error;

/// One row: words, how many when that is known, and an amount at the right edge; a quieter line under the
/// words for the figure before, ending with how far the two are apart ([change]). Where more is better
/// ([judged]), "up" is green and "down" red; the words say which either way. What a manager is to look at
/// ([marked]: a food cost over the one aimed for) stands in that line in amber, after [under] and before
/// [after].
class ReportLine extends StatelessWidget {
  const ReportLine(
    this.words,
    this.amount, {
    super.key,
    this.under = '',
    this.marked = '',
    this.after = '',
    this.count = '',
    this.change,
    this.judged = true,
    this.lessIsBetter = false,
    this.strong = false,
    this.underWide = false,
    this.below = '',
  });

  final String words;
  final String amount;
  final String under;

  /// Words of the quieter line that stand out, in amber: they say what is wrong themselves.
  final String marked;

  /// What the quieter line says after [marked]: the figure before, which [change] is read with.
  final String after;
  final String count;
  final Change? change;
  final bool judged;

  /// Up is the worse way for this figure (a food cost): "up" is written in red and "down" in green, the
  /// other way round from a sale.
  final bool lessIsBetter;
  final bool strong;

  /// The quieter line runs under the figures too, the whole width of the row: for a line too long to stand
  /// under the words alone.
  final bool underWide;

  /// One more quiet line under the quieter one, as wide as that one is: what there is more to say of the
  /// row than its own line holds (the dishes that put a category over its number).
  final String below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final further = below.isEmpty ? null : UnbrokenText(below, style: small);
    final style = TextStyle(fontWeight: strong ? FontWeight.w700 : null);
    final moved = change != null && change!.words.isNotEmpty ? change! : null;
    final movedColor = !judged || moved?.up == null
        ? null
        : movedInk(context, up: moved!.up!, lessIsBetter: lessIsBetter);
    final parts = <TextSpan>[
      if (under.isNotEmpty) TextSpan(text: under),
      if (marked.isNotEmpty)
        TextSpan(
          text: marked,
          style: TextStyle(color: markedInk(context), fontWeight: FontWeight.w600),
        ),
      if (after.isNotEmpty) TextSpan(text: after),
      if (moved != null)
        TextSpan(
          text: moved.words,
          // "up" and "down" stand out; "the same" and "nothing before" do not
          style: TextStyle(color: movedColor, fontWeight: moved.up == null ? null : FontWeight.w600),
        ),
    ];
    final quieter = parts.isEmpty
        ? null
        : UnbrokenText.rich(
            TextSpan(
              children: [
                for (final (n, part) in parts.indexed) ...[if (n > 0) const TextSpan(text: ' · '), part],
              ],
            ),
            style: small,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: LayoutBuilder(
        builder: (context, box) {
          final line = Row(
            // the count and the amount sit on the line of the words, not above a second line under them
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UnbrokenText(words, style: style),
                    if (quieter != null && !underWide) quieter,
                    if (further != null && !underWide) further,
                  ],
                ),
              ),
              // The figures never crowd the words out: where very long ones meet a very narrow row, they
              // are written smaller instead of running off the screen.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth > _wordsAtLeast ? box.maxWidth - _wordsAtLeast : 0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      if (count.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(count, style: small),
                        ),
                      // a column of its own, so the counts line up whatever the amounts
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 84),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text(
                            amount,
                            textAlign: TextAlign.end,
                            style: style.copyWith(fontFeatures: PosTheme.tabular),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
          if ((quieter == null && further == null) || !underWide) return line;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [line, ?quieter, ?further]);
        },
      ),
    );
  }

  /// The room the words keep, whatever the figures.
  static const _wordsAtLeast = 96.0;
}

num _amount(String? amount) => double.tryParse(amount ?? '') ?? 0;

/// How wide the [names] before a report's bars stand: each whole on its line, its bar 8 after the widest, and no
/// narrower than [least]. "Wed, Nov 11" in large type went on under itself.
double barNamesWide(BuildContext context, Iterable<String> names, {required double least}) =>
    columnWide(context, names, Theme.of(context).textTheme.bodyMedium, least: least - 8) + 8;

/// A row of a report's bars: its [name], its [bar], its [figures]. The names of all rows have [names] ([barNamesWide])
/// and the figures [wide], so the bars begin and end under each other. Where letters are so large that the two would
/// leave a bar next to nothing, the names go on in a second line.
class BarRow extends StatelessWidget {
  const BarRow({
    super.key,
    required this.name,
    required this.names,
    required this.bar,
    required this.figures,
    required this.wide,
  });

  final String name;
  final double names;
  final Widget bar;
  final Widget figures;
  final double wide;

  /// What a bar keeps, whatever stands beside it.
  static const _barAtLeast = 24.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: LayoutBuilder(
      builder: (context, room) => Row(
        children: [
          Container(
            width: names.clamp(0, math.max(0, room.maxWidth - wide - _barAtLeast)).toDouble(),
            padding: const EdgeInsets.only(right: 8),
            child: Text(name, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(child: bar),
          SizedBox(width: wide, child: figures),
        ],
      ),
    ),
  );
}

/// Rows of two bars, the span's thick one over the thin one of the days before, drawn to the same scale
/// ([MeterBar]: under a [GrowIn] they grow in once as the report opens). Their names have [labelWidth] at the least
/// ([barNamesWide]).
List<Widget> pairedBars(
  BuildContext context,
  List<({String key, String label, String now, String before})> rows, {
  required double labelWidth,
}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: PosTheme.tabular);
  var most = 0.0;
  for (final row in rows) {
    for (final amount in [_amount(row.now), _amount(row.before)]) {
      if (amount > most) most = amount.toDouble();
    }
  }
  Widget bar(String amount, double height, Color color) =>
      MeterBar(share: most <= 0 ? 0 : _amount(amount) / most, height: height, color: color);
  final sum = theme.textTheme.bodyMedium?.copyWith(fontFeatures: PosTheme.tabular);
  final now = columnWide(context, [for (final row in rows) dollars(row.now)], sum, least: 100);
  final wide = columnWide(context, [for (final row in rows) dollars(row.before)], small, least: now);
  final names = barNamesWide(context, [for (final row in rows) row.label], least: labelWidth);
  return [
    for (final row in rows)
      BarRow(
        key: ValueKey(row.key),
        name: row.label,
        names: names,
        bar: Column(
          children: [
            bar(row.now, 12, scheme.primary),
            const SizedBox(height: 3),
            bar(row.before, 5, scheme.outlineVariant),
          ],
        ),
        figures: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(dollars(row.now), style: sum),
            Text(dollars(row.before), style: small),
          ],
        ),
        wide: wide,
      ),
  ];
}
