import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../check_history.dart';
import '../clock.dart';
import 'asked_for.dart';
import 'expressive.dart';
import 'not_read.dart';
import 'read_bar.dart';
import 'theme.dart';
import 'tile_picture.dart';
import 'unbroken_text.dart';

/// A check's whole history, for a manager (docs/check-history.md): every step the hub keeps of it, oldest
/// first, each with when it happened, who did it and at which screen, the manager who approved it where one
/// was asked, and the picture taken with it while the hub still has one. A dish that came from or went to
/// another check opens that check's history on a tap. Nothing here changes the check. One column, so it
/// reads the same on a phone.
class CheckHistoryScreen extends StatefulWidget {
  const CheckHistoryScreen({super.key, required this.api, required this.token, required this.orderId});

  final PosApi api;

  /// The manager's session (`POST /admin/session`): the history is read with it.
  final String token;
  final String orderId;

  @override
  State<CheckHistoryScreen> createState() => _CheckHistoryScreenState();
}

class _CheckHistoryScreenState extends State<CheckHistoryScreen> {
  CheckHistory? _history;
  Unread? _error;
  int _asked = 0;

  /// What the hub said of each picture that was asked for: the picture itself, or null, which is gone. One that could
  /// not be read is not in it.
  final _photos = <String, Uint8List?>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _error = null);
    try {
      final history = await widget.api.checkHistory(widget.token, widget.orderId);
      if (mounted && ask == _asked) setState(() => _history = history);
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(
        () => _error = switch (err.status) {
          401 => const Unread("The manager's hour here is over: go back and ask for the history again."),
          // the reports were handed to this person's role and the history was not (docs/roles.md)
          403 => Unread("Only ${widget.api.powers.value.whose('history')} can read a check's history."),
          404 when err.word == Refusal.unknownId => const Unread(
            'The hub has not heard of this check yet. If it was only just rung in, wait until it is sent.',
          ),
          _ => unread(
            err,
            "This check's history",
            older: 'This hub is older than the check history. Update the hub to see it here.',
          ),
        },
      );
    }
  }

  /// The picture [id], asked of the hub until it has said something of it: once, however often its row is built.
  Future<Uint8List?> _photo(String id) async {
    if (!_photos.containsKey(id)) _photos[id] = await widget.api.eventPhoto(widget.token, id);
    return _photos[id];
  }

  /// A time of day; with the day in front when it is not the day of [beside] (an order rung for tomorrow).
  String _timeBeside(int ms, int beside) {
    final at = DateTime.fromMillisecondsSinceEpoch(ms), other = DateTime.fromMillisecondsSinceEpoch(beside);
    final sameDay = at.year == other.year && at.month == other.month && at.day == other.day;
    return sameDay ? clockTime(ms) : '${MaterialLocalizations.of(context).formatShortMonthDay(at)}, ${clockTime(ms)}';
  }

  void _open(String orderId) => Navigator.of(context).push(
    PosPageRoute<void>(
      builder: (_) => CheckHistoryScreen(api: widget.api, token: widget.token, orderId: orderId),
    ),
  );

  Future<void> _enlarge(HistoryStep step, Uint8List bytes, StepWords words) => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      key: const ValueKey('history-picture'),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox(height: 120)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(words.title, style: Theme.of(context).textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: UnbrokenText([clockTime(step.atMs), whoLine(step)].where((part) => part.isNotEmpty).join(' · ')),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _body(BuildContext context, CheckHistory history) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final local = MaterialLocalizations.of(context);
    final order = history.order;
    final opened = order.openedMs;
    final guests = order.guests;
    final count = history.steps.length;
    DateTime? day;
    final rows = <Widget>[];
    for (final (i, step) in history.steps.indexed) {
      final at = DateTime.fromMillisecondsSinceEpoch(step.atMs);
      final its = DateTime(at.year, at.month, at.day);
      if (its != day) {
        day = its;
        rows.add(
          Padding(
            key: ValueKey('history-day:${isoDay(its)}'),
            padding: EdgeInsets.only(top: rows.isEmpty ? 2 : 14, bottom: 2),
            child: Text(local.formatFullDate(its), style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
          ),
        );
      }
      final words = wordsOf(step, time: (ms) => _timeBeside(ms, step.atMs));
      final photo = step.photo;
      rows.add(
        _StepRow(
          key: ValueKey('history-step:$i'),
          time: clockTime(step.atMs),
          words: words,
          who: whoLine(step),
          warn: step.cameOff,
          onTap: step.other == null ? null : () => _open(step.other!),
          photo: photo == null
              ? null
              : _Photo(
                  key: ValueKey('history-photo:$i'),
                  ask: () => _photo(photo),
                  gone: () => _photos.containsKey(photo),
                  onTap: (bytes) => _enlarge(step, bytes, words),
                ),
        ),
      );
    }
    return [
      Text(order.where, key: const ValueKey('history-where'), style: theme.textTheme.titleLarge),
      UnbrokenText(
        [
          order.standing,
          if (order.server.isNotEmpty) 'server ${order.server}',
          if (guests != null) '$guests ${guests == 1 ? 'guest' : 'guests'}',
          if (opened != null)
            'opened ${local.formatShortMonthDay(DateTime.fromMillisecondsSinceEpoch(opened))}, ${clockTime(opened)}',
        ].join(' · '),
        key: const ValueKey('history-standing'),
        style: small,
      ),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          count == 0
              ? 'Nothing is kept of this check.'
              : '$count ${count == 1 ? 'step' : 'steps'}, the oldest first. Nothing can be changed here.',
          key: const ValueKey('history-count'),
          style: small,
        ),
      ),
      const Divider(height: 20),
      ...rows,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    final Widget body;
    if (history == null && _error != null) {
      body = NotRead.because(_error!, wordsKey: const ValueKey('history-error'), onAgain: _load);
    } else if (history == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      body = ListView(
        key: const ValueKey('history-list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: _body(context, history),
      );
    }
    return Scaffold(
      appBar: readBar(context, 'History', prefix: 'history', failed: history == null ? null : _error, onRead: _load),
      body: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: body),
      ),
    );
  }
}

/// One step: when, what happened and the lines that say the rest, who did it and where; at the edge the
/// picture taken with it, or an arrow when a tap opens the other check's history.
class _StepRow extends StatelessWidget {
  const _StepRow({
    super.key,
    required this.time,
    required this.words,
    required this.who,
    required this.warn,
    this.onTap,
    this.photo,
  });

  final String time;
  final StepWords words;
  final String who;

  /// It took something off the check: said in the colour of a void.
  final bool warn;
  final VoidCallback? onTap;
  final Widget? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(time, style: small?.copyWith(fontFeatures: PosTheme.tabular)),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  words.title,
                  style: TextStyle(fontWeight: FontWeight.w600, color: warn ? scheme.error : null),
                ),
                for (final line in words.under) Text(line),
                if (who.isNotEmpty) Text(who, style: small),
              ],
            ),
          ),
          if (photo != null) Padding(padding: const EdgeInsets.only(left: 8), child: photo),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
              child: Icon(Icons.chevron_right, size: 20, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// The picture taken with a step, small; a tap shows it large. A quiet mark once the hub no longer has it, and the sign
/// of what could not be read where the hub did not give it: that one is asked for again, by itself and by a tap.
class _Photo extends StatelessWidget {
  const _Photo({super.key, required this.ask, required this.gone, required this.onTap});

  /// Asks for it: null where the hub no longer has it ([gone]).
  final Future<Uint8List?> Function() ask;
  final bool Function() gone;
  final void Function(Uint8List bytes) onTap;

  static const _side = 44.0, _icon = 20.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget box(Widget? child) => Container(
      width: _side,
      height: _side,
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(6)),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    final none = Icon(Icons.no_photography_outlined, size: _icon, color: scheme.outline);
    return AskedFor<Uint8List>(
      ask: ask,
      until: (context, how, again) {
        if (how == Asking.reading) return box(null);
        if (gone()) return Tooltip(message: 'The picture is no longer kept', child: box(none));
        return Tooltip(
          message: 'The picture could not be read. Tap to try again',
          child: InkWell(
            onTap: again,
            child: box(
              Center(
                child: how == Asking.again
                    ? SizedBox.square(
                        dimension: _icon,
                        child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
                      )
                    : Icon(Icons.cloud_off_outlined, size: _icon, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        );
      },
      given: (context, jpeg, _) => Tooltip(
        message: 'Who was at the screen. Tap to see it large',
        child: InkWell(
          onTap: () => onTap(jpeg),
          child: box(
            Image.memory(
              jpeg,
              width: _side,
              height: _side,
              fit: BoxFit.cover,
              cacheWidth: tileDecodeWidth(context, _side),
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => none,
            ),
          ),
        ),
      ),
    );
  }
}
