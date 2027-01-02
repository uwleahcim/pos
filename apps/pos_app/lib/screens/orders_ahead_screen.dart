import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../live.dart';
import '../local_order.dart';
import '../orders_ahead.dart';
import '../takeout.dart';
import '../words.dart' show together;
import 'bar_note.dart';
import 'expressive.dart';
import 'left_open_line.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'prep_list_screen.dart';
import 'reading_column.dart';
import 'theme.dart';

/// Orders ahead (docs/catering.md): every to-go order a customer named a time for that has not been handed
/// over, by the day it is for. Each says when and for whom, what its event needs, its dishes, and the
/// money: what it comes to, what was paid on it (a deposit) and what is still to collect. An order nobody
/// sent says so, since no ticket prints for it when its time comes. Each day adds its orders up. A tap on
/// an order opens it. Under the last day stands how many open checks are older than the list goes back
/// (docs/left-open.md).
///
/// It reads the list when the hub says an order changed, and now and then while the hub cannot say. With
/// the hub away it keeps its last picture and says it may be behind.
class OrdersAheadScreen extends StatefulWidget {
  const OrdersAheadScreen({super.key, required this.api, required this.onOpen, this.onOlder});

  final PosApi api;

  /// Opens the order tapped; the list is read again when it comes back.
  final Future<void> Function(String orderId) onOpen;

  /// Lists the checks that are older than this list goes back; the list is read again on the way back.
  final Future<void> Function()? onOlder;

  @override
  State<OrdersAheadScreen> createState() => _OrdersAheadScreenState();
}

class _OrdersAheadScreenState extends State<OrdersAheadScreen> {
  OrdersAhead? _list;
  bool _read = false; // the hub answered once
  bool _old = false; // a hub from before the list
  Unread? _wrong; // why the last read failed; null once one is read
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
      final list = await widget.api.ordersAhead();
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
      final wrong = unread(err, 'The orders ahead');
      if (wrong.words != _wrong?.words) setState(() => _wrong = wrong);
    }
  }

  Future<void> _open(AheadOrder order) async {
    await widget.onOpen(order.orderId);
    if (mounted) unawaited(_reader.now());
  }

  Future<void> _older() async {
    await widget.onOlder?.call();
    if (mounted) unawaited(_reader.now());
  }

  /// The day's prep list: its dishes added up for each station.
  Future<void> _prep(AheadDay day, String heading) async {
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => PrepListScreen(api: widget.api, day: day.day, heading: heading),
      ),
    );
    if (mounted) unawaited(_reader.now(must: false));
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final older = list == null || list.leftOpen == 0 || widget.onOlder == null
        ? null
        : LeftOpenLine(count: list.leftOpen, onTap: _older);
    final Widget body;
    if (_old) {
      body = const NotRead.because(Unread('This hub does not list the orders ahead yet. Update the hub.', older: true));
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
    } else if (list.days.isEmpty) {
      body = MiddleWords(
        key: const ValueKey('ahead-none'),
        icon: Icons.event_available_outlined,
        words: 'No orders are waiting for a later time.',
        under: older,
      );
    } else {
      body = ListView(
        key: const ValueKey('ahead-list'),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          for (final day in list.days) ...[
            _DayHead(
              key: ValueKey('ahead-day:${day.day}'),
              heading: list.heading(day),
              day: day,
              onPrep: () => _prep(day, list.heading(day)),
            ),
            for (final order in day.orders)
              _AheadCard(key: ValueKey('ahead:${order.orderId}'), order: order, onTap: () => _open(order)),
          ],
          if (older != null) Padding(padding: const EdgeInsets.only(top: 12), child: older),
        ],
      );
    }
    final behind = list == null ? null : _wrong?.why;
    return Scaffold(
      // While it cannot be read again the bar says so, in its colour and under its title: the list under
      // it stays where it is (bar_note.dart).
      appBar: AppBar(
        backgroundColor: awayBarColor(context, away: behind != null),
        title: failedTitle('Orders ahead', behind, noteKey: const ValueKey('ahead-away')),
      ),
      // (on a wide screen the list keeps to a column in the middle, as the notes and the log do; on a phone
      // it has the whole width, as it had: docs/one-look.md, "A list to read keeps to a column")
      body: ReadingColumn(child: body),
    );
  }
}

/// A day's heading: the day, how many orders and guests, what its orders add up to, and the way to the
/// day's prep list.
class _DayHead extends StatelessWidget {
  const _DayHead({super.key, required this.heading, required this.day, required this.onPrep});

  final String heading;
  final AheadDay day;
  final VoidCallback onPrep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final orders = day.orders.length;
    final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: PosTheme.tabular);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 0, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: _words(theme, faint, orders)),
          TextButton.icon(
            key: ValueKey('ahead-prep:${day.day}'),
            onPressed: onPrep,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.format_list_bulleted, size: 18),
            label: const Text('Prep list'),
          ),
        ],
      ),
    );
  }

  Widget _words(ThemeData theme, TextStyle? faint, int orders) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // the day and its count wrap apart on a narrow phone with large type
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(heading, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(
              [
                orders == 1 ? '1 order' : '$orders orders',
                if (day.guests > 0) day.guests == 1 ? '1 guest' : '${day.guests} guests',
              ].join(' · '),
              style: faint,
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          [
            'Total ${dollars(day.total)}',
            if (cents(day.paid) > 0) 'paid ${dollars(day.paid)}',
            if (cents(day.paid) > 0) 'due ${dollars(day.due)}',
          ].join(' · '),
          key: ValueKey('ahead-day-money:${day.day}'),
          style: faint,
        ),
      ],
    );
  }
}

/// One order: its time and whose it is with what it comes to, what its event needs, its dishes, and the
/// money paid and due. Everything under the first line wraps, so nothing is cut on a phone.
class _AheadCard extends StatelessWidget {
  const _AheadCard({super.key, required this.order, required this.onTap});

  final AheadOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final paid = cents(order.paid);
    final due = cents(order.due);
    final event = order.eventWords;
    final dishes = order.dishWords();
    final money = paid == 0
        ? 'Nothing paid'
        : due > 0
        ? 'Paid ${dollars(order.paid)} · due ${dollars(order.due)}'
        : 'Paid';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    // (the name goes under its time where the two do not fit on one line)
                    child: Wrap(
                      spacing: 10,
                      children: [
                        Text(
                          clockTime(order.promisedMs),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontFeatures: PosTheme.tabular,
                          ),
                        ),
                        Text(
                          [
                            order.customerName.isEmpty ? 'To go' : order.customerName,
                            if (order.channel.isNotEmpty) channelLabel(order.channel).toLowerCase(),
                            if (order.orderNo != null) '#${order.orderNo}',
                          ].join(' · '),
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    dollars(order.total),
                    style: theme.textTheme.titleMedium?.copyWith(fontFeatures: PosTheme.tabular),
                  ),
                ],
              ),
              if (event.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(event, key: ValueKey('ahead-event:${order.orderId}'), style: theme.textTheme.bodyMedium),
                ),
              if (order.phone.isNotEmpty || dishes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    [if (dishes.isNotEmpty) dishes, if (order.phone.isNotEmpty) together(order.phone)].join(' · '),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: faint,
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (order.dishes == 0)
                    _Mark('No dishes yet', posColors.timerWarn, posColors.timerWarnText)
                  else if (order.unsent > 0)
                    _Mark(
                      order.unsent == order.dishes ? 'Not sent' : '${order.unsent} not sent',
                      posColors.timerLate,
                      posColors.timerLateText,
                      key: ValueKey('ahead-unsent:${order.orderId}'),
                    ),
                  if (order.stage == 'ready') _Mark('Ready', posColors.fired, posColors.firedText),
                  Text(
                    money,
                    key: ValueKey('ahead-money:${order.orderId}'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: due > 0 && paid > 0 ? FontWeight.w700 : null,
                      fontFeatures: PosTheme.tabular,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.words, this.fill, this.text, {super.key});

  final String words;
  final Color fill;
  final Color text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(8)),
    child: Text(
      words,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: text, fontWeight: FontWeight.w700),
    ),
  );
}
