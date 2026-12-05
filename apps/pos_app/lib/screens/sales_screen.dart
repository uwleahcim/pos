import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../day_report.dart';
import '../dishes_report.dart' show DishMeasure;
import '../sales_report.dart';
import '../timeclock.dart' show hoursMinutes;
import 'dishes_screen.dart';
import 'fold_away.dart';
import 'report_cards.dart';
import 'span_report.dart';
import 'theme.dart';

/// Sales over any days, for a manager (docs/sales-report.md): one day, the seven or the twenty-eight just
/// gone, or any days picked on the calendar, each figure beside the same days whole weeks earlier. The
/// headline figures first (net sales, checks, guests, the average check and guest, how long a table stood,
/// and the hours worked where the time clock is used), then what the checks come to, each day, each hour,
/// each category and kind of order, the money taken and the comps. The hub does every sum. One column, so
/// it reads the same on a phone. Under what the checks come to, the days shown can be copied as a table for
/// a spreadsheet, a line a day: what a bookkeeper enters.
class SalesScreen extends StatefulWidget {
  const SalesScreen({
    super.key,
    required this.api,
    required this.token,
    this.now = DateTime.now,
    this.pickSpan = deviceSpan,
    this.edits = false,
  });

  final PosApi api;

  /// The manager's session (`POST /admin/session`): every call here carries it.
  final String token;

  /// Whether [token] is a manager's or an owner's session: handed on to Dishes sold, which then asks for no
  /// PIN where a dish is given a food cost of its own ([DishesScreen.edits]).
  final bool edits;

  /// The time on this device: which day yesterday was.
  final DateTime Function() now;
  final PickSpan pickSpan;

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  SalesChoice _choice = SalesChoice.week;
  DateTimeRange? _other;
  SalesReport? _report;
  String? _error;
  int _asked = 0;

  /// How many times other days were picked: each time the list is a new one, laid out from its top (a list
  /// that stayed would keep its place among rows that are no longer the same).
  int _picked = 0;
  int _maxDays = 92;
  final _scroll = ScrollController();

  /// The days shown, copied as a table (docs/sales-report.md, "For the accountant"): while the hub is
  /// asked, and what came of the last asking, until other days are read.
  bool _copying = false;
  String? _copied;
  String? _copyError;

  /// The people of "By server" whose row stands open, each by [ServerSales.id], until other days are read.
  final _openServers = <String>{};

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
    setState(() {
      _error = null;
      _copying = false;
      _copied = _copyError = null;
    });
    final (from, to) = spanOf(_choice, widget.now(), first: _other?.start, last: _other?.end);
    try {
      final report = await widget.api.salesReport(widget.token, from: from, to: to);
      if (!mounted || ask != _asked) return;
      setState(() {
        _report = report;
        _maxDays = report.maxDays;
      });
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() => _error = reportError(err, 'the sales report'));
    }
  }

  /// Puts the days of [span] on the clipboard as a table: the names of the columns, a line a day and the
  /// totals, as the hub lays them out. Nothing is copied for days that are no longer the ones shown.
  Future<void> _copy(SalesSpan span) async {
    if (_copying) return;
    final ask = _asked;
    setState(() {
      _copying = true;
      _copied = _copyError = null;
    });
    String? copied, error;
    try {
      final sheet = await widget.api.salesSheet(widget.token, from: dayName(span.first), to: dayName(span.last));
      if (!mounted || ask != _asked) return;
      await Clipboard.setData(ClipboardData(text: sheet.text));
      copied = [sheet.copied, if (sheet.running) 'Today is not over, so its line will still change.'].join(' ');
    } on ApiException catch (err) {
      error = err.status == 404
          ? 'This hub is older than this table. Update the hub, then copy again.'
          : reportError(err, 'this table');
    } on PlatformException {
      error = 'This device would not take it on its clipboard.';
    }
    if (!mounted || ask != _asked) return;
    setState(() {
      _copying = false;
      _copied = copied;
      _copyError = error;
    });
  }

  void _pick(SalesChoice choice) {
    if (_scroll.hasClients) _scroll.jumpTo(0); // other days are read from their top
    setState(() {
      _choice = choice;
      _report = null;
      _picked++;
      _openServers.clear();
    });
    _load();
  }

  Future<void> _pickOther() async {
    final picked = await askOtherDays(context, widget.pickSpan, _other, maxDays: _maxDays, prefix: 'sales');
    if (picked == null || !mounted) return;
    _other = picked;
    _pick(SalesChoice.other);
  }

  static num _n(String? amount) => double.tryParse(amount ?? '') ?? 0;

  /// A figure of the span with the one before under it and how far apart they are. A figure there was
  /// nothing of before says only that.
  Widget _figure(
    String key,
    String words, {
    required String now,
    required String before,
    required Change change,
    String note = '',
    bool judged = true,
    bool headline = false,
  }) => FigureTile(
    key: ValueKey(key),
    label: words,
    figure: now,
    before: [if (note.isNotEmpty) note, if (before != '–' && change.words != _nothing) '$before before'].join(' · '),
    change: change,
    judged: judged,
    headline: headline,
  );

  static const _nothing = 'nothing before';

  /// A row of a split of the sales, with what the same name came to in the days before under it and how far
  /// apart the two are.
  Widget _split(
    String key,
    DayRow row,
    List<DayRow> before, {
    required String words,
    String count = '',
    List<String> about = const [],
    bool minus = false,
    bool judged = true,
  }) {
    final was = before.where((other) => other.name == row.name && other.group == row.group).firstOrNull;
    final amount = was?.amount ?? '0.00';
    final change = changeWords(_n(row.amount), _n(amount));
    return ReportLine(
      key: ValueKey(key),
      words,
      dollars(minus ? '-${row.amount}' : row.amount),
      count: count,
      under: [...about, if (change.words != _nothing) '${dollars(minus ? '-$amount' : amount)} before'].join(' · '),
      change: change,
      judged: judged,
    );
  }

  /// The report as a page of cards (`ReportPage`): the days and the figures it opens with across the top,
  /// then what was sold and when in the first column, and who sold it and how it was paid in the second.
  ({List<Widget> lead, List<Widget> first, List<Widget> second, List<Widget> foot}) _body(
    BuildContext context,
    SalesReport report,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final span = report.span, before = report.before;
    final weeks = report.weeksBack;
    final many = span.dayCount > 1;
    final clock = span.clock, clockBefore = before.clock;
    String orDash(String? amount) => amount == null ? '–' : dollars(amount);
    String count(int n, String one, String more) => '$n ${n == 1 ? one : more}';

    final beforeHours = {for (final row in before.hours) row.hour: row};
    final hours = [...span.hours, ...before.hours.where((row) => span.hours.every((mine) => mine.hour != row.hour))]
      ..sort((a, b) => _place(a.hour).compareTo(_place(b.hour)));
    final spanHours = {for (final row in span.hours) row.hour: row};

    final figures = [
      _figure(
        'sales-net',
        'Net sales',
        now: dollars(span.net),
        before: dollars(before.net),
        change: changeWords(_n(span.net), _n(before.net)),
        headline: true,
      ),
      _figure(
        'sales-checks',
        'Checks',
        now: '${span.checks}',
        before: '${before.checks}',
        change: changeWords(span.checks, before.checks),
      ),
      _figure(
        'sales-guests',
        'Guests',
        now: '${span.guests}',
        before: '${before.guests}',
        change: changeWords(span.guests, before.guests),
      ),
      _figure(
        'sales-per-check',
        'Average check',
        now: orDash(span.perCheck),
        before: orDash(before.perCheck),
        change: changeWords(_n(span.perCheck), _n(before.perCheck)),
      ),
      _figure(
        'sales-per-guest',
        'Average per guest',
        now: orDash(span.perGuest),
        before: orDash(before.perGuest),
        change: changeWords(_n(span.perGuest), _n(before.perGuest)),
      ),
      _figure(
        'sales-turn',
        'A table, opened to closed',
        now: span.turnMinutes == null ? '–' : minutesWords(span.turnMinutes!),
        before: before.turnMinutes == null ? '–' : minutesWords(before.turnMinutes!),
        change: changeWords(span.turnMinutes ?? 0, before.turnMinutes ?? 0),
        note: count(span.turnTables, 'table', 'tables'),
        judged: false,
      ),
      if (clock != null) ...[
        _figure(
          'sales-hours',
          'Hours worked',
          now: hoursMinutes(clock.workedMs),
          before: hoursMinutes(clockBefore?.workedMs ?? 0),
          change: changeWords(clock.workedMs, clockBefore?.workedMs ?? 0),
          note: count(clock.people, 'person', 'people'),
          judged: false,
        ),
        _figure(
          'sales-per-hour',
          'Net sales per hour worked',
          now: orDash(clock.netPerHour),
          before: orDash(clockBefore?.netPerHour),
          change: changeWords(_n(clock.netPerHour), _n(clockBefore?.netPerHour)),
        ),
      ],
    ];
    final lead = [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: SpanHeading(
          prefix: 'sales',
          first: span.first,
          last: span.last,
          beforeFirst: before.first,
          beforeLast: before.last,
          running: span.running,
          nowMs: report.nowMs,
        ),
      ),
      FigureTiles(key: const ValueKey('sales-figures'), tiles: figures),
      if (clock != null && clock.unended > 0)
        Padding(
          key: const ValueKey('sales-unended'),
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            '${count(clock.unended, 'shift', 'shifts')} nobody clocked out of: '
            'the hours are too many until ${clock.unended == 1 ? 'it is' : 'they are'} corrected under Hours.',
            style: TextStyle(color: scheme.error),
          ),
        ),
    ];
    final sold = <Widget>[
      ReportHeading('Sales', total: dollars(span.total), key: const ValueKey('sales-sales')),
      ReportLine('Dishes sold', dollars(span.gross), key: const ValueKey('sales-gross')),
      if (isMoney(span.discountTotal))
        ReportLine('Comps and discounts', dollars('-${span.discountTotal}'), key: const ValueKey('sales-discounts')),
      ReportLine('Net sales', dollars(span.net)),
      if (isMoney(span.charges)) ReportLine('Charges', dollars(span.charges)),
      if (isMoney(span.gratuity)) ReportLine('Gratuity', dollars(span.gratuity), under: 'Paid over to staff'),
      ReportLine(
        'Sales tax',
        dollars(span.tax),
        under: span.exempt.count > 0 ? span.exempt.words : '',
        underWide: true,
        key: const ValueKey('sales-tax'),
      ),
      ReportLine('Total', dollars(span.total), strong: true, key: const ValueKey('sales-total')),
      ListTile(
        key: const ValueKey('sales-sheet'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.table_chart_outlined),
        title: Text(many ? 'Copy each day for the accountant' : 'Copy the day for the accountant'),
        subtitle: Text(
          _copyError ??
              _copied ??
              'A line a day to paste into a spreadsheet: sales, tax, comps, voids and the money taken.',
          key: const ValueKey('sales-sheet-said'),
          style: _copyError != null ? TextStyle(color: scheme.error) : null,
        ),
        trailing: _copying
            ? const SizedBox.square(
                key: ValueKey('sales-sheet-busy'),
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                _copied != null ? Icons.check : Icons.copy,
                key: ValueKey('sales-sheet-${_copied != null ? 'done' : 'copy'}'),
              ),
        onTap: _copying ? null : () => _copy(span),
      ),
    ];
    final first = <Widget>[
      ReportCard(foot: 4, children: sold),
      if (span.foodCost case final cost?) ReportCard(children: _leaves(context, report, cost)),
      if (span.days.length > 1)
        ReportCard(
          children: [
            ReportHeading('By day', total: dollars(span.net), key: const ValueKey('sales-by-day')),
            Text(
              'Net sales of each day. The thin bar and the small figure are the same day '
              '${weeks == 1 ? 'a week' : '$weeks weeks'} before.',
              style: small,
            ),
            const SizedBox(height: 4),
            ...pairedBars(context, [
              for (final (i, day) in span.days.indexed)
                (
                  key: 'sales-day:${dayName(day.day)}',
                  label: MaterialLocalizations.of(context).formatMediumDate(day.day),
                  now: day.net,
                  before: i < before.days.length ? before.days[i].net : '0.00',
                ),
            ], labelWidth: 92),
          ],
        ),
      if (hours.isNotEmpty)
        ReportCard(
          children: [
            ReportHeading('By hour', total: dollars(span.gross), key: const ValueKey('sales-by-hour')),
            Text(
              'This and each list below splits the dishes sold, before comps and tax'
              '${many ? ': every day of the span added up by the hour of the day' : ''}.',
              style: small,
            ),
            const SizedBox(height: 4),
            ...pairedBars(context, [
              for (final row in hours)
                (
                  key: 'sales-hour:${row.hour}',
                  label: hourLabel(row.hour),
                  now: spanHours[row.hour]?.amount ?? '0.00',
                  before: beforeHours[row.hour]?.amount ?? '0.00',
                ),
            ], labelWidth: 64),
          ],
        ),
    ];
    final second = <Widget>[
      if (span.categories.isNotEmpty)
        ReportCard(
          children: [
            ReportHeading('By category', total: dollars(span.gross), key: const ValueKey('sales-categories')),
            for (final menu in span.menus) ...[
              if (span.menus.length > 1) _Label(menu.name.isEmpty ? 'Other' : menu.name, amount: dollars(menu.amount)),
              for (final row in span.categoriesOf(menu.group))
                _split(
                  'sales-category:${menu.group}:${row.name}',
                  row,
                  before.categories,
                  words: row.name,
                  count: '${row.count}×',
                ),
            ],
            ListTile(
              key: const ValueKey('sales-dishes'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.format_list_numbered),
              title: const Text('Each dish of these days, best to worst'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                PosPageRoute<void>(
                  builder: (_) => DishesScreen(
                    api: widget.api,
                    token: widget.token,
                    now: widget.now,
                    pickSpan: widget.pickSpan,
                    choice: _choice,
                    other: _other,
                    edits: widget.edits,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const _Label('By kind of order'),
            for (final row in span.kinds)
              _split(
                'sales-kind:${row.name}',
                row,
                before.kinds,
                words: kindLabel(row.name),
                about: [count(row.count, 'check', 'checks'), if (row.guests > 0) count(row.guests, 'guest', 'guests')],
              ),
          ],
        ),
      if (span.servers.isNotEmpty) ReportCard(children: _servers(context, report)),
      ReportCard(
        children: [
          ReportHeading('Money taken', total: dollars(span.takenTotal), key: const ValueKey('sales-taken')),
          Text(
            'Every payment recorded in ${many ? 'these days' : 'the day'}, whatever check it was for.',
            style: small,
          ),
          if (span.taken.isEmpty) const Text('No payment was recorded.'),
          for (final row in span.taken)
            _split(
              'sales-taken:${row.name}',
              row,
              before.taken,
              words: methodLabel(row.name),
              about: [count(row.count, 'payment', 'payments')],
              judged: false,
            ),
        ],
      ),
      ReportCard(
        children: [
          ReportHeading(
            'Comps and discounts',
            total: isMoney(span.discountTotal) ? dollars('-${span.discountTotal}') : '',
            key: const ValueKey('sales-off'),
          ),
          if (span.discounts.isEmpty) const Text('No comp and no discount.'),
          for (final row in span.discounts)
            _split(
              'sales-discount:${row.name}',
              row,
              before.discounts,
              words: row.name,
              count: '${row.count}×',
              minus: true,
              judged: false,
            ),
        ],
      ),
    ];
    final foot = [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Text(
          'A day runs from 4 AM to 4 AM. A check counts on the day it was opened, or on the day it is for when '
          'that is later; a check voided whole is no sale. Every sale and every payment is in these figures. '
          "A table's time is the middle one of the tables closed: half stood longer, half not as long. "
          'Voids, and each check still open, are in The day.',
          key: const ValueKey('sales-note'),
          style: small,
        ),
      ),
    ];
    return (lead: lead, first: first, second: second, foot: foot);
  }

  /// What the dishes sold leave after what they cost to make (docs/cost-per-dish.md), where the menu says
  /// what any of them costs: the dishes a cost is known for, their cost, what is left, the same of each
  /// day, and the way to each dish. A dish with no cost is left out and said so, never counted as free.
  List<Widget> _leaves(BuildContext context, SalesReport report, FoodCost cost) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final span = report.span, was = report.before.foodCost;
    final rest = _n(span.gross) - _n(cost.sales);
    final some = rest >= 0.005; // dishes were sold that no cost is known for
    final days = span.days.length > 1 && span.days.any((day) => day.foodCost != null);
    return [
      ReportHeading('After cost', total: dollars(cost.left), key: const ValueKey('sales-cost')),
      ReportLine(
        key: const ValueKey('sales-costed'),
        some ? 'Dishes sold that have a cost' : 'Dishes sold',
        dollars(cost.sales),
        under: some
            ? 'Dishes sold for ${dollars(rest.toStringAsFixed(2))} more have no cost typed: left out here.'
            : '',
        underWide: true,
      ),
      ReportLine(
        key: const ValueKey('sales-cost-made'),
        'What they cost to make',
        dollars('-${cost.cost}'),
        under: cost.percentWords,
      ),
      ReportLine(
        key: const ValueKey('sales-left'),
        'That leaves',
        dollars(cost.left),
        under: leftBeside(cost, was).before,
        change: leftBeside(cost, was).change,
        strong: true,
      ),
      if (days) ...[
        const SizedBox(height: 4),
        const _Label('What each day leaves'),
        for (final day in span.days)
          ReportLine(
            key: ValueKey('sales-left-day:${dayName(day.day)}'),
            MaterialLocalizations.of(context).formatMediumDate(day.day),
            day.foodCost == null ? '–' : dollars(day.foodCost!.left),
            under: day.foodCost?.percentWords ?? (isMoney(day.gross) ? 'no cost typed for what sold' : ''),
          ),
      ],
      ListTile(
        key: const ValueKey('sales-cost-dishes'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.savings_outlined),
        title: const Text('Each dish by what it leaves'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => DishesScreen(
              api: widget.api,
              token: widget.token,
              now: widget.now,
              pickSpan: widget.pickSpan,
              choice: _choice,
              other: _other,
              measure: DishMeasure.left,
              edits: widget.edits,
            ),
          ),
        ),
      ),
      Text(
        'What a dish was sold for minus what it costs you to make, as the menu editor has it. Comps and '
        'discounts are not taken off, and wages, rent and every other cost are not in it.',
        key: const ValueKey('sales-cost-note'),
        style: small,
      ),
    ];
  }

  /// The span by whose check it was (docs/sales-report.md, "By server"): a row for each person a check of
  /// these days names as its server, in the hub's order, with what their checks came to beside the days
  /// before. Each row opens to the rest of what the hub says of them.
  List<Widget> _servers(BuildContext context, SalesReport report) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return [
      ReportHeading('By server', total: dollars(report.span.net), key: const ValueKey('sales-servers')),
      Text(
        'Net sales by whose check it is: the person who opened it, or the one it was given to. '
        'A row opens to the rest of their figures.',
        key: const ValueKey('sales-servers-note'),
        style: small,
      ),
      const SizedBox(height: 4),
      for (final row in report.span.servers)
        _server(context, row, report.before.serverLike(row), last: identical(row, report.span.servers.last)),
    ];
  }

  /// One person of "By server": their net sales, with how many checks and guests, the average guest and
  /// the days before under them, then what was voided or taken off their checks where anything was. [was]
  /// is the same person in the days before, or null where they had nothing then. A thin line parts each from
  /// the next; the [last] has the section's own under it.
  Widget _server(BuildContext context, ServerSales row, ServerSales? was, {bool last = false}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final id = row.id, open = _openServers.contains(id);
    String count(int n, String one, String more) => '$n ${n == 1 ? one : more}';
    ({String before, Change change}) beside(String? now, String? before, {bool minus = false}) {
      final change = changeWords(_n(now), _n(before));
      // nothing to hold it beside: they were not there before, or it was nothing then
      final alone = was == null || before == null || change.words.isEmpty || change.words == _nothing;
      return (before: alone ? '' : '${dollars(minus ? '-$before' : before)} before', change: change);
    }

    final net = beside(row.net, was?.net);
    final about = [
      row.checks > 0 ? count(row.checks, 'check', 'checks') : 'No check in these days',
      if (row.guests > 0) count(row.guests, 'guest', 'guests'),
      if (row.perGuest != null) '${dollars(row.perGuest!)} a guest',
      if (row.nobody) 'no server on them, as on an order from the website',
      if (row.checks == 0 && row.rangCount > 0) 'rang in ${dollars(row.rang)} on other checks',
      if (net.before.isNotEmpty) net.before,
    ];
    final off = [
      if (row.voidCount > 0) '${dollars(row.voids)} voided after sending (${row.voidCount}×)',
      if (isMoney(row.discounts)) '${dollars(row.discounts)} comps and discounts (${row.discountCount}×)',
      if (row.voidedCount > 0) '${count(row.voidedCount, 'check', 'checks')} voided whole',
    ];

    Widget line(
      String key,
      String words,
      String now,
      String? before, {
      int? times,
      String note = '',
      bool minus = false,
      bool judged = true,
    }) {
      final held = beside(now, before, minus: minus);
      return ReportLine(
        key: ValueKey('sales-server-$key:$id'),
        words,
        dollars(minus && isMoney(now) ? '-$now' : now),
        count: times == null ? '' : '$times×',
        under: [if (note.isNotEmpty) note, if (held.before.isNotEmpty) held.before].join(' · '),
        change: held.change,
        judged: judged,
        underWide: note.isNotEmpty, // a line that explains itself is long: it runs under the figures too
      );
    }

    Widget average(String key, String words, String? now, String? before) {
      final held = beside(now, before);
      return ReportLine(
        key: ValueKey('sales-server-$key:$id'),
        words,
        now == null ? '–' : dollars(now),
        under: held.before,
        change: held.change,
      );
    }

    return Column(
      key: ValueKey('sales-server:$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey('sales-server-row:$id'),
          onTap: () => setState(() => open ? _openServers.remove(id) : _openServers.add(id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ReportLine(
                        row.called,
                        dollars(row.net),
                        under: about.join(' · '),
                        change: net.change,
                        underWide: true,
                        strong: true,
                      ),
                      if (off.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(off.join(' · '), key: ValueKey('sales-server-off:$id'), style: small),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3, left: 4),
                    child: FoldArrow(
                      out: open,
                      size: 22,
                      color: scheme.onSurfaceVariant,
                      semanticLabel: open ? 'Close' : 'The rest of their figures',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Unfold(
          open: open,
          builder: (context) => Padding(
            key: ValueKey('sales-server-more:$id'),
            padding: const EdgeInsets.only(left: 16, right: 28, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line('gross', row.nobody ? 'Dishes on these checks' : 'Dishes on their checks', row.gross, was?.gross),
                line(
                  'discounts',
                  'Comps and discounts',
                  row.discounts,
                  was?.discounts,
                  times: row.discountCount,
                  minus: true,
                  judged: false,
                ),
                average('per-check', 'Average check', row.perCheck, was?.perCheck),
                average('per-guest', 'Average per guest', row.perGuest, was?.perGuest),
                line('voids', 'Voided after sending', row.voids, was?.voids, times: row.voidCount, judged: false),
                line(
                  'voided',
                  'Checks voided whole',
                  row.voided,
                  was?.voided,
                  times: row.voidedCount,
                  note: 'no sale: in no figure above',
                  judged: false,
                ),
                line(
                  'rang',
                  row.nobody ? 'Rung in with no name' : 'Rang in themselves',
                  row.rang,
                  was?.rang,
                  times: row.rangCount,
                  note: row.nobody ? 'dishes nobody of the staff rang in' : 'dishes they rang in, on any check',
                  judged: false,
                ),
              ],
            ),
          ),
        ),
        if (!last) const Divider(height: 9),
      ],
    );
  }

  /// Where an hour falls in a night: from 4 AM round to 3 AM, and dishes with no time kept last.
  static int _place(int? hour) => hour == null ? 24 : (hour - 4) % 24;

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (_error != null) {
      body = SpanError(prefix: 'sales', message: _error!, onRetry: _load);
    } else if (report == null) {
      body = SpanReading(prefix: 'sales', many: _choice == SalesChoice.fourWeeks || _choice == SalesChoice.other);
    } else {
      final page = _body(context, report);
      body = KeyedSubtree(
        key: ValueKey(_picked),
        child: ReportPage(
          listKey: const ValueKey('sales-list'),
          controller: _scroll,
          lead: page.lead,
          first: page.first,
          second: page.second,
          foot: page.foot,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sales'),
        actions: [
          IconButton(
            key: const ValueKey('sales-refresh'),
            tooltip: 'Read again',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      // The buttons that pick the days stand over the page's own edge, whichever width it is drawn at.
      body: Column(
        children: [
          ReportTop(
            child: SpanChips(prefix: 'sales', choice: _choice, other: _other, onPick: _pick, onOther: _pickOther),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// The name of a list inside a section, with what it came to when that is worth saying.
class _Label extends StatelessWidget {
  const _Label(this.title, {this.amount});

  final String title;
  final String? amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Row(
        children: [
          Expanded(child: Text(title, style: style)),
          if (amount != null) Text(amount!, style: style?.copyWith(fontFeatures: PosTheme.tabular)),
        ],
      ),
    );
  }
}
