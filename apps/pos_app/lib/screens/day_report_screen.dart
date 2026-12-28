import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../day_report.dart';
import '../timeclock.dart' show hoursMinutes;
import '../words.dart' show capital;
import 'adjustments_screen.dart';
import 'check_history_screen.dart';
import 'expressive.dart';
import 'grow_in.dart';
import 'left_open_line.dart';
import 'left_open_screen.dart';
import 'not_read.dart';
import 'read_bar.dart';
import 'report_cards.dart';
import 'say.dart';
import 'span_report.dart' show reportError;
import 'theme.dart';
import 'time_clock_screen.dart';
import 'unbroken_text.dart';
import 'words_room.dart';

Future<DateTime?> _deviceDay(BuildContext context, DateTime from) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: from.isAfter(now) ? now : from,
    firstDate: DateTime(now.year - 2, now.month, now.day),
    lastDate: DateTime(now.year, now.month, now.day + 60), // an order can be rung for a day to come
    helpText: 'The day to read',
  );
}

enum _Which { today, yesterday, other }

/// The day's report, for a manager (docs/day-report.md): what is still open before going home, what the day
/// sold and what its checks come to, the money taken by how it was paid, the sales by category, by kind of
/// order, by who rang them in and by hour, and what came off the checks. For the day that is running,
/// yesterday or any other day; Print puts it on paper where the bills print. The hub does every sum. It
/// opens on the day's four figures on tiles and reads on in cards, in one column on a phone and two on a
/// tablet (docs/reports-look.md).
class DayReportScreen extends StatefulWidget {
  const DayReportScreen({
    super.key,
    required this.api,
    required this.token,
    this.device,
    this.now = DateTime.now,
    this.pickDay = _deviceDay,
  });

  final PosApi api;

  /// The manager's session (`POST /admin/session`): every call here carries it.
  final String token;

  /// This terminal, for the screens opened from here.
  final String? device;

  /// The time on this device: which day yesterday was.
  final DateTime Function() now;
  final PickDay pickDay;

  @override
  State<DayReportScreen> createState() => _DayReportScreenState();
}

class _DayReportScreenState extends State<DayReportScreen> {
  _Which _which = _Which.today;
  DateTime? _other;
  DayReport? _report;
  Unread? _error;
  int _asked = 0;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The day asked for, as the hub names one; null for the day that is running, which the hub knows best.
  String? get _day => switch (_which) {
    _Which.today => null,
    _Which.yesterday => serviceDay(widget.now().subtract(const Duration(days: 1))),
    _Which.other => dayName(_other!),
  };

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _error = null);
    try {
      final report = await widget.api.dayReport(widget.token, day: _day);
      if (mounted && ask == _asked) setState(() => _report = report);
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() => _error = reportError(err, "the day's report"));
    }
  }

  void _pick(_Which which) {
    setState(() {
      _which = which;
      _report = null;
    });
    _load();
  }

  Future<void> _pickOther() async {
    final picked = await widget.pickDay(context, _other ?? widget.now());
    if (picked == null || !mounted) return;
    _other = picked;
    _pick(_Which.other);
  }

  Future<void> _print() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _printing = true);
    String said;
    try {
      final own = widget.api.settings.billPrinter;
      final at = await widget.api.printDay(widget.token, day: _day, printer: own.isEmpty ? null : own);
      said = at.isEmpty ? 'The day is printing' : 'The day is printing at $at';
    } on ApiException catch (err) {
      said = switch (err.status) {
        401 || 403 => "The manager's hour here is over: go back and open Location again.",
        _ when err.unsure => tookTooLong(err, may: 'The day may still have printed', again: 'printing')!,
        _ => notDone(err, 'nothing was printed'),
      };
    }
    if (!mounted) return;
    setState(() => _printing = false);
    messenger.say(SnackBar(key: const ValueKey('day-printed'), content: Text(said)));
  }

  /// The checks older than the report names (docs/left-open.md). What was closed there is gone from it.
  Future<void> _olderChecks() async {
    await LeftOpenScreen.fromReport(context, api: widget.api, token: widget.token, device: widget.device ?? '');
    if (mounted) unawaited(_load());
  }

  /// A check that still needs something: a tap opens its whole history (docs/check-history.md). One that is
  /// [over] says by how much it was paid over, and what it owes on any other list.
  Widget _check(DayCheck check, {String? note, bool over = false}) => InkWell(
    key: ValueKey(over ? 'day-paid-over:${check.orderId}' : 'day-check:${check.orderId}'),
    onTap: () => Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => CheckHistoryScreen(api: widget.api, token: widget.token, orderId: check.orderId),
      ),
    ),
    child: _Line(
      check.where,
      over ? '${dollars(check.over)} over' : dollars(check.due),
      under: capital(
        [
          ?note,
          if (check.server.isNotEmpty) check.server,
          if (check.openedMs != null) 'opened ${clockTime(check.openedMs!)}',
          if (check.unsent > 0) '${check.unsent} ${check.unsent == 1 ? 'dish' : 'dishes'} not sent',
          if (check.closedWhy.isNotEmpty) check.closedWhy,
          if (check.closedApprovedBy.isNotEmpty) 'approved by ${check.closedApprovedBy}',
        ].join(' · '),
      ),
    ),
  );

  List<Widget> _stillOpen(BuildContext context, DayReport report) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final clock = report.clock;
    final local = MaterialLocalizations.of(context);
    return [
      ReportHeading(
        report.today ? 'Still open' : 'Still open from this day',
        total: isMoney(report.due) ? dollars(report.due) : '',
        key: const ValueKey('day-open'),
      ),
      if (report.allClosed)
        Row(
          key: const ValueKey('day-all-closed'),
          children: [
            Icon(Icons.check_circle, size: 20, color: goodInk(context)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                report.checks == 0 && report.today
                    ? 'Nothing is open.'
                    : 'Nothing: every check is closed and paid${clock != null ? ', and nobody is on the clock' : ''}.',
              ),
            ),
          ],
        )
      else ...[
        if (report.open.isNotEmpty) ...[
          _Label('${report.open.length} ${report.open.length == 1 ? 'check' : 'checks'} still open'),
          for (final check in report.open) _check(check),
        ],
        if (report.unpaid.isNotEmpty) ...[
          _Label('Closed, but not paid in full'),
          for (final check in report.unpaid) _check(check),
        ],
        if (report.paidOver.isNotEmpty) ...[
          const _Label('Paid more than they come to'),
          for (final check in report.paidOver) _check(check, over: true),
        ],
        if (report.earlier.isNotEmpty) ...[
          _Label('Open from earlier days'),
          for (final check in report.earlier)
            _check(check, note: local.formatShortMonthDay(DateTime.tryParse(check.day) ?? report.day)),
        ],
        if (report.leftOpen > 0)
          LeftOpenLine(count: report.leftOpen, alignment: Alignment.centerLeft, onTap: _olderChecks),
        if ([report.open, report.unpaid, report.paidOver, report.earlier].any((list) => list.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Tap a check to read its history.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (report.unsent > 0)
          Padding(
            key: const ValueKey('day-unsent'),
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${report.unsent} ${report.unsent == 1 ? 'dish was' : 'dishes were'} never sent to the kitchen.',
              style: TextStyle(color: scheme.error),
            ),
          ),
        if (clock != null && clock.onNow.isNotEmpty)
          Padding(
            key: const ValueKey('day-on-clock'),
            padding: const EdgeInsets.only(top: 6),
            child: Text('Still on the clock: ${clock.onNow.join(', ')}'),
          ),
        if (clock != null && clock.unended > 0)
          Padding(
            key: const ValueKey('day-unended'),
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${clock.unended} ${clock.unended == 1 ? 'shift' : 'shifts'} nobody clocked out of: '
              'correct ${clock.unended == 1 ? 'it' : 'them'} under Hours.',
              style: TextStyle(color: scheme.error),
            ),
          ),
      ],
    ];
  }

  /// The page: the day and its four figures across the top, then what to see to and the money in the first
  /// column, how the sales split and what came off in the second.
  ({List<Widget> lead, List<Widget> first, List<Widget> second}) _body(BuildContext context, DayReport report) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final clock = report.clock;
    final most = report.hours.fold<double>(0, (m, row) {
      final amount = double.tryParse(row.amount) ?? 0;
      return amount > m ? amount : m;
    });
    final sum = theme.textTheme.bodyMedium?.copyWith(fontFeatures: PosTheme.tabular);
    final sums = columnWide(context, [for (final row in report.hours) dollars(row.amount)], sum, least: 96);
    final cameOff =
        report.discounts.isNotEmpty ||
        report.voids.count > 0 ||
        report.takenOff.count > 0 ||
        report.voidedChecks.count > 0;
    final owing = report.open.length + report.unpaid.length;
    final payments = report.taken.fold<int>(0, (sum, row) => sum + row.count);
    final lead = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              MaterialLocalizations.of(context).formatFullDate(report.day),
              key: const ValueKey('day-date'),
              style: theme.textTheme.titleMedium,
            ),
            UnbrokenText(
              report.today
                  ? 'The day is still running: read at ${clockTime(report.nowMs)}. A day runs from 4 AM to 4 AM.'
                  : 'From 4 AM that morning to 4 AM the next.',
              style: small,
            ),
          ],
        ),
      ),
      FigureTiles(
        key: const ValueKey('day-figures'),
        tiles: [
          FigureTile(
            key: const ValueKey('day-figure:net'),
            label: 'Net sales',
            figure: dollars(report.net),
            headline: true,
          ),
          FigureTile(
            key: const ValueKey('day-figure:checks'),
            label: 'Checks',
            figure: '${report.checks}',
            before: '${report.guests} ${report.guests == 1 ? 'guest' : 'guests'}',
          ),
          FigureTile(
            key: const ValueKey('day-figure:taken'),
            label: 'Money taken',
            figure: dollars(report.takenTotal),
            before: '$payments ${payments == 1 ? 'payment' : 'payments'}',
          ),
          FigureTile(
            key: const ValueKey('day-figure:due'),
            label: 'Still owed',
            figure: dollars(report.due),
            before: owing == 0 ? '' : '$owing ${owing == 1 ? 'check' : 'checks'}',
            warn: isMoney(report.due),
          ),
        ],
      ),
    ];
    final sales = [
      ReportHeading('Sales', total: dollars(report.total), key: const ValueKey('day-sales')),
      _Line('Dishes sold', dollars(report.gross), key: const ValueKey('day-gross')),
      if (isMoney(report.discountTotal))
        _Line('Comps and discounts', dollars('-${report.discountTotal}'), key: const ValueKey('day-discounts')),
      _Line('Net sales', dollars(report.net), key: const ValueKey('day-net')),
      if (isMoney(report.charges)) _Line('Charges', dollars(report.charges)),
      if (isMoney(report.gratuity)) _Line('Gratuity', dollars(report.gratuity), under: 'Paid over to staff'),
      _Line(
        'Sales tax',
        dollars(report.tax),
        under: report.exempt.count > 0 ? report.exempt.words : '',
        key: const ValueKey('day-tax'),
      ),
      _Line('Total', dollars(report.total), strong: true, key: const ValueKey('day-total')),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '${report.checks} ${report.checks == 1 ? 'check' : 'checks'} · '
          '${report.guests} ${report.guests == 1 ? 'guest' : 'guests'}',
          key: const ValueKey('day-checks'),
          style: small,
        ),
      ),
    ];
    final taken = [
      ReportHeading('Money taken', total: dollars(report.takenTotal), key: const ValueKey('day-taken')),
      Text('Every payment recorded during the day, whatever check it was for.', style: small),
      if (report.taken.isEmpty) const Text('No payment was recorded.'),
      for (final row in report.taken)
        _Line(
          key: ValueKey('day-taken:${row.name}'),
          methodLabel(row.name),
          dollars(row.amount),
          under: '${row.count} ${row.count == 1 ? 'payment' : 'payments'}',
        ),
      if (isMoney(report.forOtherDays))
        _Line(
          'Of it, for checks of other days',
          dollars(report.forOtherDays),
          faint: true,
          key: const ValueKey('day-other-days'),
        ),
      if (isMoney(report.onVoided))
        _Line(
          'Of it, on checks voided since',
          dollars(report.onVoided),
          under: 'Money was taken and the check then voided: see that it went back.',
          warn: true,
          key: const ValueKey('day-on-voided'),
        ),
      const SizedBox(height: 10),
      const _Label("The day's checks"),
      _Line('Come to', dollars(report.total)),
      _Line('Paid this day', dollars(report.paidThisDay), key: const ValueKey('day-paid')),
      if (isMoney(report.paidOtherDays))
        _Line('Paid on other days', dollars(report.paidOtherDays), key: const ValueKey('day-paid-other')),
      if (isMoney(report.over))
        _Line(
          'Paid over',
          dollars(report.over),
          under: 'More was paid than the check comes to',
          warn: true,
          key: const ValueKey('day-over'),
        ),
      _Line('Still owed', dollars(report.due), strong: true, warn: isMoney(report.due), key: const ValueKey('day-due')),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'The cash in the drawer is not counted here yet, so nothing says over or short: '
          'count it against Cash above.',
          style: small,
        ),
      ),
    ];
    final categories = [
      if (report.categories.isNotEmpty) ...[
        ReportHeading('By category', total: dollars(report.gross), key: const ValueKey('day-categories')),
        Text('This and each list below splits the dishes sold, before comps and tax.', style: small),
        for (final menu in report.menus) ...[
          if (report.menus.length > 1) _Label(menu.name.isEmpty ? 'Other' : menu.name, amount: dollars(menu.amount)),
          for (final row in report.categoriesOf(menu.group))
            _Line(
              key: ValueKey('day-category:${menu.group}:${row.name}'),
              row.name,
              dollars(row.amount),
              count: '${row.count}×',
            ),
        ],
        const SizedBox(height: 10),
        const _Label('By kind of order'),
        for (final row in report.kinds)
          _Line(
            key: ValueKey('day-kind:${row.name}'),
            kindLabel(row.name),
            dollars(row.amount),
            under: [
              '${row.count} ${row.count == 1 ? 'check' : 'checks'}',
              if (row.guests > 0) '${row.guests} ${row.guests == 1 ? 'guest' : 'guests'}',
            ].join(' · '),
          ),
        const SizedBox(height: 10),
        const _Label('Rung in by'),
        for (final (i, row) in report.staff.indexed)
          _Line(
            key: ValueKey('day-staff:$i'),
            row.name.isEmpty ? 'Nobody named' : row.name,
            dollars(row.amount),
            count: '${row.count}×',
          ),
        const SizedBox(height: 10),
        const _Label('By hour'),
        for (final row in report.hours)
          Padding(
            key: ValueKey('day-hour:${row.hour}'),
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(width: 64, child: Text(hourLabel(row.hour))),
                Expanded(
                  child: MeterBar(
                    share: most <= 0 ? 0 : ((double.tryParse(row.amount) ?? 0) / most).clamp(0.0, 1.0),
                    color: scheme.primary,
                  ),
                ),
                SizedBox(
                  width: sums,
                  child: Text(dollars(row.amount), textAlign: TextAlign.end, style: sum),
                ),
              ],
            ),
          ),
      ],
    ];
    final off = [
      const ReportHeading('Came off the checks', key: ValueKey('day-off')),
      if (!cameOff) const Text('No comp, no discount and no void.'),
      for (final row in report.discounts)
        _Line(key: ValueKey('day-discount:${row.name}'), row.name, dollars('-${row.amount}'), count: '${row.count}×'),
      if (report.voids.count > 0)
        _Line(
          'Voided after sending',
          dollars(report.voids.amount),
          count: '${report.voids.count}×',
          key: const ValueKey('day-voids'),
        ),
      if (report.takenOff.count > 0)
        _Line(
          'Taken off before sending',
          dollars(report.takenOff.amount),
          count: '${report.takenOff.count}×',
          key: const ValueKey('day-taken-off'),
        ),
      if (report.voidedChecks.count > 0)
        _Line(
          'Checks voided whole',
          dollars(report.voidedChecks.amount),
          count: '${report.voidedChecks.count}×',
          key: const ValueKey('day-voided-checks'),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey('day-adjustments'),
          onPressed: () => Navigator.of(context).push(
            PosPageRoute<void>(
              builder: (_) => AdjustmentsScreen(api: widget.api, token: widget.token),
            ),
          ),
          child: const Text('Each one, with who and why'),
        ),
      ),
    ];
    final exempt = [
      if (report.exempt.count > 0) ...[
        ReportHeading('Tax exempt', total: dollars(report.exempt.sales), key: const ValueKey('day-exempt')),
        Text(
          'Checks a manager marked exempt from sales tax. Their sales are in the figures above; '
          'only the tax was not charged.',
          style: small,
        ),
        _Line('Tax not charged', dollars(report.exempt.tax), key: const ValueKey('day-exempt-tax')),
        for (final row in report.exempt.checks)
          _Line(
            key: ValueKey('day-exempt:${row.check.orderId}'),
            row.organisation,
            dollars(row.check.total),
            under: [
              row.check.where,
              if (row.certificate.isNotEmpty) 'Certificate ${row.certificate}',
              if (row.approvedBy.isNotEmpty) 'approved by ${row.approvedBy}',
            ].join(' · '),
          ),
      ],
    ];
    final also = [
      if (report.typed.count > 0 || report.later.count > 0 || clock != null) ...[
        const ReportHeading('Also', key: ValueKey('day-also')),
        if (report.typed.count > 0)
          _Line(
            'Typed prices',
            dollars(report.typed.amount),
            count: '${report.typed.count}×',
            under: 'Off-menu dishes and market prices, in the sales above',
            key: const ValueKey('day-typed'),
          ),
        if (report.later.count > 0)
          _Line(
            'Rung for another day',
            dollars(report.later.amount),
            count: '${report.later.count}×',
            under: "Not in this day's sales: they count on the day they are for",
            key: const ValueKey('day-later'),
          ),
        if (clock != null)
          InkWell(
            key: const ValueKey('day-hours'),
            onTap: () => Navigator.of(context).push(
              PosPageRoute<void>(
                builder: (_) =>
                    TimeClockScreen(api: widget.api, token: widget.token, device: widget.device, now: widget.now),
              ),
            ),
            child: _Line(
              'Hours worked',
              hoursMinutes(clock.workedMs),
              under: '${clock.people} ${clock.people == 1 ? 'person' : 'people'} · open the hours',
            ),
          ),
      ],
    ];
    return (
      lead: lead,
      first: [
        ReportCard(children: _stillOpen(context, report)),
        ReportCard(children: sales),
        ReportCard(children: taken),
      ],
      second: [
        if (categories.isNotEmpty) ReportCard(children: categories),
        ReportCard(foot: 4, children: off),
        if (exempt.isNotEmpty) ReportCard(children: exempt),
        if (also.isNotEmpty) ReportCard(children: also),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (report == null && _error != null) {
      body = NotRead.because(_error!, wordsKey: const ValueKey('day-error'), onAgain: _load);
    } else if (report == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      final page = _body(context, report);
      // (a page of its own for each day read: its bars grow in as it opens)
      body = KeyedSubtree(
        key: ValueKey(report.day),
        child: ReportPage(listKey: const ValueKey('day-list'), lead: page.lead, first: page.first, second: page.second),
      );
    }
    return Scaffold(
      appBar: readBar(
        context,
        'The day',
        prefix: 'day',
        failed: report == null ? null : _error,
        onRead: _load,
        first: [
          IconButton(
            key: const ValueKey('day-print'),
            tooltip: 'Print it where the bills print',
            icon: const Icon(Icons.print_outlined),
            onPressed: report == null || _printing ? null : _print,
          ),
        ],
      ),
      body: Column(
        children: [
          ReportTop(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('day:today'),
                      label: const Text('Today'),
                      selected: _which == _Which.today,
                      onSelected: (_) => _pick(_Which.today),
                    ),
                    ChoiceChip(
                      key: const ValueKey('day:yesterday'),
                      label: const Text('Yesterday'),
                      selected: _which == _Which.yesterday,
                      onSelected: (_) => _pick(_Which.yesterday),
                    ),
                    ChoiceChip(
                      key: const ValueKey('day:other'),
                      avatar: const Icon(Icons.calendar_month_outlined, size: 18),
                      label: Text(
                        _which == _Which.other && _other != null
                            ? MaterialLocalizations.of(context).formatShortMonthDay(_other!)
                            : 'Another day',
                      ),
                      selected: _which == _Which.other,
                      onSelected: (_) => _pickOther(),
                    ),
                  ],
                ),
              ),
            ),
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

/// One row: words, how many when that is known, and an amount at the right edge; a quieter line under the
/// words when there is more to say.
class _Line extends StatelessWidget {
  const _Line(
    this.words,
    this.amount, {
    super.key,
    this.under = '',
    this.count = '',
    this.strong = false,
    this.faint = false,
    this.warn = false,
  });

  final String words;
  final String amount;
  final String under;
  final String count;
  final bool strong;
  final bool faint;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final color = warn
        ? scheme.error
        : faint
        ? scheme.onSurfaceVariant
        : null;
    final style = TextStyle(fontWeight: strong ? FontWeight.w700 : null, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        // the count and the amount sit on the line of the words, not above a second line under them
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(words, style: style),
                if (under.isNotEmpty) UnbrokenText(under, style: small),
              ],
            ),
          ),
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
    );
  }
}
