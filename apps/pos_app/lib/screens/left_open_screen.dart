import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../address_list.dart' show counted;
import '../api.dart';
import '../clock.dart';
import '../day_report.dart' show DayCheck, dollars;
import '../left_open.dart';
import '../live.dart';
import '../money.dart' show cents;
import 'bar_note.dart';
import 'check_history_screen.dart';
import 'discount_sheet.dart' show ApprovalDialog;
import 'expressive.dart';
import 'fold_away.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'reading_column.dart';
import 'row_card.dart';
import 'row_with_button.dart';
import 'say.dart';
import 'theme.dart';
import 'unbroken_text.dart';

/// Older checks (docs/left-open.md): every check that is still open although nobody touched it for three days,
/// by the day it was opened or promised for. The lists leave them out and end with how many there are. A tap on
/// one opens it.
///
/// A manager closes them in one go, or those of one day: one PIN, for these checks and no others. The hub
/// closes some of them a call, so the button says how far it got, and stopped half way (the hub is gone, the
/// screen is left) it has closed what it said. Nothing is voided or marked paid by it.
///
/// It reads the list when the hub says an order changed, and now and then while the hub cannot say. With the
/// hub away it keeps its last picture and says it may be behind.
class LeftOpenScreen extends StatefulWidget {
  const LeftOpenScreen({super.key, required this.api, required this.device, required this.onOpen});

  /// The screen as a report opens it, with the report's own session ([token]): a check opens its history, as
  /// every check on a report does, for somebody who may read it ([history]).
  static Future<void> fromReport(
    BuildContext context, {
    required PosApi api,
    required String token,
    required String device,
    bool history = true,
  }) {
    final navigator = Navigator.of(context);
    Future<void> read(String orderId) => navigator.push(
      PosPageRoute<void>(
        builder: (_) => CheckHistoryScreen(api: api, token: token, orderId: orderId),
      ),
    );
    return navigator.push(
      PosPageRoute<void>(
        builder: (_) => LeftOpenScreen(api: api, device: device, onOpen: history ? read : null),
      ),
    );
  }

  final PosApi api;
  final String device;

  /// Opens the check tapped; the list is read again when it comes back. Null for somebody who may open none.
  final Future<void> Function(String orderId)? onOpen;

  @override
  State<LeftOpenScreen> createState() => _LeftOpenScreenState();
}

class _LeftOpenScreenState extends State<LeftOpenScreen> {
  /// Up to this many checks stand under their days from the start; with more, each day's come out at a tap.
  static const _few = 20;

  LeftOpen? _list;
  bool _read = false; // the hub answered once
  bool _old = false; // a hub from before the list
  Unread? _wrong; // why the last read failed; null once one is read
  final _out = <String>{}; // the days whose checks show
  ({int asked, int closed})? _closing; // while they are being closed: how many of how many are
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _load);
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_closing == null && _poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      // (while they are being closed every change is one of these: the list is read once they are)
      if (change.anyOrder && _closing == null) _reader();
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
      final list = await widget.api.leftOpen();
      if (!mounted) return;
      // the same answer as last time comes back as the same object: nothing to draw again
      if (_read && _wrong == null && identical(list, _list)) return;
      setState(() {
        if (!_read && list != null && list.sum.count <= _few) _out.addAll([for (final day in list.days) day.day]);
        _list = list;
        _old = list == null;
        _read = true;
        _wrong = null;
      });
    } on ApiException catch (err) {
      _poll.missed();
      if (!mounted) return;
      final wrong = unread(err, 'The older checks');
      if (wrong.words != _wrong?.words) setState(() => _wrong = wrong);
    }
  }

  Future<void> _open(DayCheck check) async {
    await widget.onOpen?.call(check.orderId);
    if (mounted) unawaited(_reader.now());
  }

  /// Closes them all, or those of one [day], once a manager gave their PIN for it. The hub is asked again until
  /// it has none of them left, and the button says how far it is.
  Future<void> _close([LeftOpenDay? day]) async {
    final sum = day?.sum ?? _list?.sum;
    if (sum == null || _closing != null) return;
    final word = await showDialog<String>(
      context: context,
      builder: (_) => ApprovalDialog(
        api: widget.api,
        device: widget.device,
        orderId: leftOpenId,
        purpose: 'void',
        what: sum.closing(of: day?.heading),
      ),
    );
    if (word == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    var closed = 0;
    String? stopped; // why it did not get to the last of them
    setState(() => _closing = (asked: sum.count, closed: 0));
    try {
      while (mounted) {
        final done = await widget.api.closeLeftOpen(approval: word, day: day?.day);
        closed += done.closed;
        if (done.left == 0) break;
        if (done.closed == 0) {
          stopped = 'The hub closes no more of them.'; // (and some are left: it would go on for ever)
          break;
        }
        if (mounted) setState(() => _closing = (asked: sum.count, closed: closed));
      }
    } on ApiException catch (err) {
      stopped = closed == 0 ? notDone(err, 'no check was closed') : because(err);
    }
    messenger.say(
      SnackBar(
        key: const ValueKey('left-open-said'),
        content: Text(switch ((stopped, closed)) {
          (null, 1) => '1 check is closed.',
          (null, _) => '${counted(closed)} checks are closed.',
          (final why?, 0) => why,
          (final why?, _) => '${counted(closed)} of ${sum.checks} are closed. $why',
        }),
      ),
    );
    if (!mounted) return;
    setState(() => _closing = null);
    unawaited(_reader.now());
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final Widget body;
    if (_old) {
      body = const NotRead.because(Unread('This hub does not list the older checks yet. Update the hub.', older: true));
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
      body = const MiddleWords(
        key: ValueKey('left-open-none'),
        icon: Icons.task_alt,
        words: 'No older checks are open.',
      );
    } else {
      body = ListView.builder(
        key: const ValueKey('left-open-list'),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: list.days.length + 1,
        itemBuilder: (context, i) => i == 0 ? _Sums(list: list) : _day(list.days[i - 1]),
      );
    }
    final behind = list == null ? null : _wrong?.why;
    final closing = _closing;
    return Scaffold(
      // While it cannot be read again the bar says so, in its colour and under its title: the list under it
      // stays where it is (bar_note.dart).
      appBar: AppBar(
        backgroundColor: awayBarColor(context, away: behind != null),
        title: failedTitle('Older checks', behind, noteKey: const ValueKey('left-open-away')),
      ),
      body: ReadingColumn(child: body),
      bottomNavigationBar: list == null || (list.days.isEmpty && closing == null)
          ? null
          : ReadingColumn.foot(
              button: FilledButton.icon(
                key: const ValueKey('left-open-close'),
                onPressed: closing == null ? _close : null,
                icon: closing == null
                    ? const Icon(Icons.task_alt)
                    : SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          value: closing.closed == 0 ? null : closing.closed / closing.asked,
                        ),
                      ),
                label: closing == null
                    ? Text(list.sum.closeAll)
                    : Text(
                        closing.closed == 0
                            ? 'Closing ${closing.asked == 1 ? '1 check' : '${counted(closing.asked)} checks'}…'
                            : '${counted(closing.closed)} of ${counted(closing.asked)} closed',
                        key: const ValueKey('left-open-progress'),
                      ),
              ),
            ),
    );
  }

  /// One day: its heading, which a tap folds its checks out under, and the button that closes them.
  Widget _day(LeftOpenDay day) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final out = _out.contains(day.day);
    return Column(
      key: ValueKey('left-open-of:${day.day}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: out,
          child: RowWithButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            leading: FoldArrow(out: out, color: scheme.onSurfaceVariant),
            title: UnbrokenText(
              day.heading,
              key: ValueKey('left-open-day:${day.day}'),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            says: Text(
              day.sum.words,
              key: ValueKey('left-open-day-sums:${day.day}'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: PosTheme.tabular,
              ),
            ),
            // (with its number: "Close" beside an arrow reads as folding the day away)
            button: 'Close ${counted(day.sum.count)}',
            buttonKey: ValueKey('left-open-close:${day.day}'),
            onPressed: _closing == null ? () => _close(day) : null,
            onTap: () => setState(() => out ? _out.remove(day.day) : _out.add(day.day)),
          ),
        ),
        Unfold(
          open: out,
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final check in day.orders)
                Padding(
                  padding: const EdgeInsets.only(bottom: RowCard.gap),
                  child: _Check(
                    key: ValueKey('left-open:${check.orderId}'),
                    check: check,
                    onTap: widget.onOpen == null ? null : () => _open(check),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Over the days: how many checks there are and what is owed on them, and what closing them does.
class _Sums extends StatelessWidget {
  const _Sums({required this.list});

  final LeftOpen list;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnbrokenText(list.words, key: const ValueKey('left-open-sums'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Nobody has touched them since, so the lists leave them out. Closing them voids nothing and marks '
            'nothing paid: what is owed stays in the report of its day.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// One of the checks, as the day's report names it: its number or table and whose it is, who had it, when it
/// was opened, and what is owed on it.
class _Check extends StatelessWidget {
  const _Check({super.key, required this.check, required this.onTap});

  final DayCheck check;

  /// Null where it opens nothing.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final owes = cents(check.due) > 0;
    final under = [
      if (check.openedMs != null) 'opened ${clockTime(check.openedMs!)}',
      if (check.server.isNotEmpty) check.server,
      if (check.unsent > 0) check.unsent == 1 ? '1 dish not sent' : '${check.unsent} dishes not sent',
    ].join(' · ');
    return RowCard(
      leading: Icon(
        check.tab
            ? Icons.local_bar_outlined
            : check.orderType == 'takeout'
            ? Icons.shopping_bag_outlined
            : Icons.table_restaurant_outlined,
        size: 24,
        color: scheme.onSurfaceVariant,
      ),
      title: Text(check.where, style: theme.textTheme.titleMedium),
      subtitle: under.isEmpty
          ? null
          : UnbrokenText(under, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              owes ? '${dollars(check.due)} due' : 'Paid',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: owes ? FontWeight.w700 : null,
                color: owes ? null : scheme.onSurfaceVariant,
                fontFeatures: PosTheme.tabular,
              ),
            ),
          ),
          if (onTap != null) ...[const SizedBox(width: 4), const Icon(Icons.chevron_right)],
        ],
      ),
      onTap: onTap,
    );
  }
}
