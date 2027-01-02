import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../day_report.dart' show dollars;
import '../sales_report.dart';
import '../suggestions_report.dart';
import 'not_read.dart';
import 'read_bar.dart';
import 'report_cards.dart';
import 'span_report.dart';
import 'unbroken_text.dart';

/// Suggestions taken over any days, for a manager (docs/goes-with.md, "Suggestions taken"): how many dishes
/// were added from the tray "Goes with ..." on the order screen and for how much, who added them, and under
/// which dish, each with how many of that dish went out. A dish that suggests something and went out with
/// nothing added is listed too, after the others. The hub does every sum and puts every list in its order;
/// this only says them.
///
/// It reads the sales and changes none: a suggested dish is a sale like any other.
class SuggestionsScreen extends StatefulWidget {
  const SuggestionsScreen({
    super.key,
    required this.api,
    required this.token,
    this.now = DateTime.now,
    this.pickSpan = deviceSpan,
  });

  final PosApi api;

  /// The manager's session (`POST /admin/session`): every call here carries it.
  final String token;

  /// The time on this device: which day yesterday was.
  final DateTime Function() now;
  final PickSpan pickSpan;

  @override
  State<SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends State<SuggestionsScreen> {
  SalesChoice _choice = SalesChoice.week;
  DateTimeRange? _other;
  SuggestionsReport? _report;
  Unread? _error;
  int _asked = 0;

  /// How many times other days were picked: each time the list is a new one, laid out from its top.
  int _picked = 0;
  int _maxDays = 92;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _error = null);
    final (from, to) = spanOf(_choice, widget.now(), first: _other?.start, last: _other?.end);
    try {
      final report = await widget.api.suggestionsReport(widget.token, from: from, to: to);
      if (!mounted || ask != _asked) return;
      setState(() {
        _report = report;
        _maxDays = report.maxDays;
      });
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() => _error = reportError(err, 'the report of suggestions taken'));
    }
  }

  void _pick(SalesChoice choice) {
    if (_scroll.hasClients) _scroll.jumpTo(0); // other days are read from their top
    setState(() {
      _choice = choice;
      _report = null;
      _picked++;
    });
    _load();
  }

  Future<void> _pickOther() async {
    final picked = await askOtherDays(context, widget.pickSpan, _other, maxDays: _maxDays, prefix: 'suggestions');
    if (picked == null || !mounted) return;
    _other = picked;
    _pick(SalesChoice.other);
  }

  /// The page: the days and the two figures across the top, who added them in the first column, each dish
  /// with what was added to it and then the dishes sold with nothing added in the second (on a phone: in
  /// that order, one under the other). A card is built when it comes near the screen; its rows are as many
  /// as the menu has dishes that suggest something.
  ({List<Widget> lead, List<Widget> first, List<Widget> second, List<Widget> foot}) _rows(
    BuildContext context,
    SuggestionsReport report,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget heading(String key, String words, String under) => Column(
      key: ValueKey(key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportHeading(words),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(under, style: small),
        ),
      ],
    );
    final read = clockTime(report.nowMs);
    final many = calendarDays(report.first, report.last) > 1;
    final took = report.took, nothing = report.tookNothing;
    final lead = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UnbrokenText(
              spanDays(context, report.first, report.last),
              key: const ValueKey('suggestions-days'),
              style: theme.textTheme.titleMedium,
            ),
            if (report.running)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${many ? 'The last day' : 'The day'} is still running: read at $read. '
                  'Its figures will still move.',
                  key: const ValueKey('suggestions-running'),
                  style: small,
                ),
              ),
          ],
        ),
      ),
      FigureTiles(
        key: const ValueKey('suggestions-figures'),
        tiles: [
          FigureTile(
            key: const ValueKey('suggestions-total'),
            label: 'Suggested dishes added',
            figure: manyWords(report.taken),
            headline: true,
          ),
          FigureTile(
            key: const ValueKey('suggestions-money'),
            label: 'They were sold for',
            figure: dollars(report.amount),
          ),
        ],
      ),
      if (report.dishes.isEmpty && report.staff.isEmpty)
        const ReportCard(
          key: ValueKey('suggestions-none'),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Nothing was added from "Goes with" in these days, and no dish that suggests something was sold. '
                'A manager says what goes with a dish in the menu editor, on the dish.',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
    ];
    final byStaff = [
      if (report.staff.isNotEmpty) ...[
        heading('suggestions-by-staff', 'Who added them', 'Whoever rang the suggested dish in, the most first.'),
        for (final person in report.staff)
          ReportLine(
            key: ValueKey('suggestion-staff:${person.staffId ?? person.name}'),
            person.called,
            dollars(person.amount),
            count: '${manyWords(person.taken)}×',
          ),
      ],
    ];
    final byDish = [
      if (took.isNotEmpty) ...[
        heading('suggestions-by-dish', 'With which dish', 'Under each dish, what was added from its suggestions.'),
        for (final (place, dish) in took.indexed) ...[
          if (place > 0) const Divider(height: 9),
          ReportLine(
            key: ValueKey('suggestion-dish:${dish.item}'),
            dish.name,
            dollars(dish.amount),
            count: '${manyWords(dish.taken)}×',
            under: dish.words,
            strong: true,
          ),
          for (final added in dish.added)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: ReportLine(
                key: ValueKey('suggestion-added:${dish.item}:${added.item}'),
                added.name,
                // suggested with it today, and nobody took it in these days
                added.taken == 0 ? 'none' : dollars(added.amount),
                count: added.taken == 0 ? '' : '${manyWords(added.taken)}×',
              ),
            ),
        ],
      ],
    ];
    final withNothing = [
      if (nothing.isNotEmpty) ...[
        heading(
          'suggestions-nothing',
          'Sold with nothing added',
          'They suggest something today, and nobody added it in these days.',
        ),
        for (final dish in nothing)
          ReportLine(
            key: ValueKey('suggestion-dish:${dish.item}'),
            dish.name,
            '${manyWords(dish.sold)} sold',
            under: dish.added.isEmpty ? '' : 'Suggests ${dish.added.map((added) => added.name).join(', ')}',
          ),
      ],
    ];
    final foot = [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: UnbrokenText(
          'A dish counts here when it was added from the tray "Goes with" on the order screen, at its menu '
          'price, on the day of its check. The same dish rung from the menu is not counted, and neither is one '
          'voided or taken off. "Sold" is how many of the dish went out in these days on every kind of order, '
          'online ones too, where nothing is suggested. More than one dish can be added with one, so more can '
          'be added than were sold. Counting starts the day the hub and the apps were updated: nothing was '
          'marked before. A day runs from 4 AM to 4 AM.',
          key: const ValueKey('suggestions-note'),
          style: small,
        ),
      ),
    ];
    return (
      lead: lead,
      first: [if (byStaff.isNotEmpty) ReportCard(children: byStaff)],
      second: [
        if (byDish.isNotEmpty) ReportCard(children: byDish),
        if (withNothing.isNotEmpty) ReportCard(children: withNothing),
      ],
      foot: foot,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (report == null && _error != null) {
      body = SpanError(prefix: 'suggestions', why: _error!, onRetry: _load);
    } else if (report == null) {
      body = SpanReading(prefix: 'suggestions', many: _choice == SalesChoice.fourWeeks || _choice == SalesChoice.other);
    } else {
      final page = _rows(context, report);
      body = KeyedSubtree(
        key: ValueKey(_picked),
        child: ReportPage(
          listKey: const ValueKey('suggestions-list'),
          controller: _scroll,
          lead: page.lead,
          first: page.first,
          second: page.second,
          columns: true, // (days with nothing taken have no second column)
          foot: page.foot,
        ),
      );
    }
    return Scaffold(
      appBar: readBar(
        context,
        'Suggestions taken',
        prefix: 'suggestions',
        failed: report == null ? null : _error,
        onRead: _load,
      ),
      body: Column(
        children: [
          ReportTop(
            child: SpanChips(prefix: 'suggestions', choice: _choice, other: _other, onPick: _pick, onOther: _pickOther),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
