import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../live.dart';
import '../prep_list.dart';
import 'bar_note.dart';
import 'expressive.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'say.dart';
import 'theme.dart';

/// The prep list of one day (docs/catering.md): what the day's orders ahead need made, added up dish by
/// dish for each station that cooks them, with the day's orders at its head. The dishes are in the kitchen's
/// own words, as its tickets have them. Print sends the same list to paper.
///
/// It reads the list again when the hub says an order changed, and now and then while the hub cannot say.
class PrepListScreen extends StatefulWidget {
  const PrepListScreen({super.key, required this.api, required this.day, required this.heading});

  final PosApi api;

  /// The day of service, `2026-11-21`, and what Orders ahead calls it ("Tomorrow", "Sat, Nov 21").
  final String day;
  final String heading;

  @override
  State<PrepListScreen> createState() => _PrepListScreenState();
}

class _PrepListScreenState extends State<PrepListScreen> {
  PrepList? _list;
  bool _read = false; // the hub answered once
  bool _old = false; // a hub from before the prep list
  Unread? _wrong; // why the last read failed; null once one is read
  bool _printing = false;
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _load);
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.anyOrder) _reader();
    });
    unawaited(_reader.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _live?.cancel();
    _reader.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _poll.asked();
    try {
      final list = await widget.api.prepList(widget.day);
      if (!mounted) return;
      // the same answer as last time comes back as the same object: nothing to draw again
      if (_read && _wrong == null && identical(list, _list)) return;
      setState(() {
        _list = list;
        _old = list == null;
        _read = true;
        _wrong = null;
      });
    } on ApiException catch (err) {
      _poll.missed();
      if (!mounted) return;
      final wrong = unread(err, 'The prep list');
      if (wrong.words != _wrong?.words) setState(() => _wrong = wrong);
    }
  }

  Future<void> _print() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _printing = true);
    String said;
    try {
      final own = widget.api.settings.billPrinter;
      final at = await widget.api.printPrep(widget.day, printer: own.isEmpty ? null : own);
      said = at.isEmpty ? 'The prep list is printing' : 'The prep list is printing at $at';
    } on ApiException catch (err) {
      said = switch (err.status) {
        _ when err.unsure => tookTooLong(err, may: 'The prep list may still have printed', again: 'printing')!,
        404 || 405 => 'This hub does not print prep lists yet: update it',
        _ => notDone(err, 'nothing was printed'),
      };
    }
    if (!mounted) return;
    setState(() => _printing = false);
    messenger.say(SnackBar(content: Text(said, key: const ValueKey('prep-printed'))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = _list;
    final Widget body;
    if (_old) {
      body = const NotRead.because(Unread('This hub does not make prep lists yet. Update the hub.', older: true));
    } else if (list == null) {
      body = _wrong == null
          ? const Center(child: ExpressiveLoadingIndicator())
          : NotRead.because(
              _wrong!,
              onAgain: () {
                setState(() => _wrong = null); // reading again, and it shows
                unawaited(_reader.now());
              },
            );
    } else if (list.dishes == 0) {
      body = const MiddleWords(
        key: ValueKey('prep-none'),
        icon: Icons.checklist_rtl_outlined,
        words: 'No dishes are on an order for this day.',
      );
    } else {
      final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: PosTheme.tabular);
      // the orders stand under each other, whatever hour each is for
      final hour = faint?.copyWith(fontWeight: FontWeight.w700);
      final hours = columnWide(context, [for (final order in list.orders) clockTime(order.promisedMs)], hour);
      body = ListView(
        key: const ValueKey('prep-list'),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Text(list.summed, key: const ValueKey('prep-summed'), style: theme.textTheme.titleSmall),
          if (list.unsent > 0) Padding(padding: const EdgeInsets.only(top: 8), child: _Notice(list.unsentWords)),
          const SizedBox(height: 10),
          for (final order in list.orders)
            Padding(
              key: ValueKey('prep-order:${order.orderId}'),
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    // (what the order is goes under its time where the two do not fit on one line)
                    child: Wrap(
                      spacing: 10,
                      children: [
                        SizedBox(
                          width: hours,
                          child: Text(clockTime(order.promisedMs), style: hour),
                        ),
                        Text(order.words, style: faint),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(order.dishes == 1 ? '1 dish' : '${order.dishes} dishes', style: faint),
                ],
              ),
            ),
          for (final station in list.stations) ...[
            Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 2),
              child: Text(
                station.name,
                key: ValueKey('prep-station:${station.station ?? ''}'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const Divider(height: 8),
            for (final row in station.rows) _DishRow(row: row, byWhen: list.manyTimes),
          ],
        ],
      );
    }
    final behind = list == null ? null : _wrong?.why;
    return Scaffold(
      // While it cannot be read again the bar says so, in its colour and under its title: the list under
      // it stays where it is (bar_note.dart).
      appBar: AppBar(
        backgroundColor: awayBarColor(context, away: behind != null),
        // the day first: it is what a narrow bar must not cut off
        title: failedTitle('${widget.heading} · Prep list', behind, noteKey: const ValueKey('prep-away')),
        actions: [
          // (there from the start, grey until there is something to print: the day beside it stands still)
          IconButton(
            key: const ValueKey('prep-print'),
            tooltip: 'Print the prep list',
            onPressed: list == null || list.dishes == 0 || _printing ? null : _print,
            icon: const Icon(Icons.print_outlined),
          ),
        ],
      ),
      body: body,
    );
  }
}

/// Something the reader must not miss: dishes on the day's orders that nobody sent.
class _Notice extends StatelessWidget {
  const _Notice(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    final posColors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: posColors.timerLate, borderRadius: BorderRadius.circular(8)),
      child: Text(
        words,
        key: const ValueKey('prep-unsent'),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: posColors.timerLateText, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// One dish: how many, what, and by when the first; under it the combination it is a part of, and how some
/// of them are wanted when not plain.
class _DishRow extends StatelessWidget {
  const _DishRow({required this.row, required this.byWhen});

  final PrepRow row;
  final bool byWhen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final count = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontFeatures: PosTheme.tabular);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // the counts stand in a column of their own, so the eye runs down them
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: Text('${row.qty}', textAlign: TextAlign.right, style: count),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.label, style: theme.textTheme.titleMedium),
                if (row.header.isNotEmpty) Text('with ${row.header}', style: faint),
                for (final way in row.ways)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${way.qty} × ${way.words}', style: theme.textTheme.bodyMedium),
                  ),
              ],
            ),
          ),
          if (byWhen)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 3),
              child: Text('by ${clockTime(row.firstMs)}', style: faint?.copyWith(fontFeatures: PosTheme.tabular)),
            ),
        ],
      ),
    );
  }
}
