import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../live.dart';
import '../price_changes.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'price_changes_back.dart';
import 'reading_column.dart';
import 'say.dart';
import 'span_report.dart' show ReportLine;

/// The prices that changed (docs/price-changes.md): each time new prices were saved, newest first, with
/// every price the save changed, what it was and what it is. It is for whoever has to say the same on the
/// website's menu and on a printed one: they read from it, or print it with the button of a save, at the
/// printer this screen keeps for its bills. The POS changes neither menu, and nothing here is sent anywhere.
///
/// The hub reads its own log of the menu and decides everything in the list ([PriceChanges]); this screen
/// shows it. The newest save is open as the list comes up, and a tap on a save opens it to its prices or
/// closes it. A save may hold every price of the menu (a raise by a percent), so the list is built a
/// screenful at a time and a save opens at once, as a category of the page of every price does.
///
/// Another terminal may save prices while the list is up. Nothing in it moves for that: the button that
/// reads it again gets a mark, and the list is the new one once somebody presses it (docs/nothing-shifts.md).
///
/// "Put prices back" under an open save puts what each of its prices was back on the menu, as one save by
/// whoever pressed (price_changes_back.dart): the one thing here that changes the menu. A box lists every
/// price first, and the hub is told what it listed.
///
/// Opened from the menu editor's page of every price, with the manager's session the editor has.
class PriceChangesScreen extends StatefulWidget {
  const PriceChangesScreen({super.key, required this.api, required this.token, this.unsaved, this.onPutBack, this.now});

  final PosApi api;
  final String token;

  /// Whether the menu editor behind holds changes nobody saved, asked at each press of "Put prices back":
  /// it saves the menu at the hub, after which those could not be saved, so nothing is put back while it
  /// says so.
  final bool Function()? unsaved;

  /// Old prices were put back at a press here, so the menu has others: the editor behind reads it again.
  final VoidCallback? onPutBack;

  /// What time it is, for "Today" and "Yesterday"; the device's clock when left out.
  final DateTime Function()? now;

  @override
  State<PriceChangesScreen> createState() => _PriceChangesScreenState();
}

/// What the screen says when the hub turns the session away.
const priceChangesHourOver = "The manager's hour here is over: go back and open the menu editor again.";

/// What the note over the list says.
const priceChangesNote =
    'Each time new prices were saved, the newest first, with what every price was and what it is now. '
    'Read from it, or print it, while you change the menu on your website and your printed menu: neither '
    'is changed from here, and nothing is sent anywhere.';

/// A line of the list: a save's heading, and under an open one its Print, the names its prices stand under
/// and the prices.
sealed class _Line {
  const _Line(this.save);
  final PriceSave save;
}

class _Head extends _Line {
  const _Head(super.save, {required this.first, required this.underPrices});
  final bool first;

  /// The save listed before it is open: this heading stands under that one's last price.
  final bool underPrices;
}

/// The buttons of an open save: Print, and Put prices back.
class _Print extends _Line {
  const _Print(super.save);
}

class _Title extends _Line {
  const _Title(super.save, this.n, this.words);
  final int n;
  final String words;
}

class _Price extends _Line {
  const _Price(super.save, this.n, this.what, this.prices);
  final int n;
  final String what;
  final String prices;
}

class _PriceChangesScreenState extends State<PriceChangesScreen> {
  PriceChanges? _list; // what the hub listed, once it answered
  String? _stopped; // why the list could not be read
  bool _old = false; // a hub from before the list
  bool _reading = false;
  int _asked = 0;
  bool _news = false; // the hub lists something else since: a mark on the button that reads it again
  final _open = <int>{}; // the saves opened to their prices, by the hub's number for each
  final _printing = <int>{}; // the saves a print is being asked for
  int? _putting; // the save whose old prices the hub is being asked to put back
  late final _told = Paced(const Duration(seconds: 1), _hear);
  StreamSubscription<LiveChange>? _live;

  @override
  void initState() {
    super.initState();
    _live = widget.api.live.changes.listen((change) {
      // (the prices that wait are heard too: the day a stretch ends is theirs, and whether one still does)
      if (change.menu || change.pricesAhead || change.everything) _told();
    });
    unawaited(_read());
  }

  @override
  void dispose() {
    unawaited(_live?.cancel());
    _told.cancel();
    super.dispose();
  }

  /// Everything a list says, in one line: two lists that say the same are the same list.
  static String _mark(PriceChanges list) => [
    for (final save in list.saves) ...[
      '${save.save}',
      save.by,
      '${save.ends}',
      for (final size in save.sizes) '${size.category}/${size.whole}/${size.prices}/${size.has}/${size.back}',
      for (final option in save.options)
        '${option.group}/${option.option}/${option.prices}/${option.has}/${option.back}',
    ],
  ].join('|');

  DateTime get _now => (widget.now ?? DateTime.now)();

  /// The list is [list] from now on: what a read brought, or the hub's answer to a press.
  void _show(PriceChanges list) {
    // The newest save is open as the list comes up; one saved since stands open too, as it is asked for.
    final newest = list.saves.firstOrNull?.save;
    if (newest != null && newest != _list?.saves.firstOrNull?.save) _open.add(newest);
    _list = list;
    _old = false;
    _news = false;
    _reading = false;
  }

  /// Reads the list: as the screen opens, and when somebody asks for it again.
  Future<void> _read() async {
    final ask = ++_asked;
    setState(() {
      _stopped = null;
      _reading = true;
    });
    try {
      final list = await widget.api.priceChanges(widget.token);
      if (!mounted || ask != _asked) return;
      setState(() => _show(list));
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() {
        _reading = false;
        _old = err.status == 404;
        _stopped = switch (err.status) {
          401 || 403 => priceChangesHourOver,
          404 => 'This hub does not list the prices that changed yet. Update the hub.',
          null => 'The hub is not answering.',
          _ => (err.detail?['message'] as String?) ?? err.message,
        };
      });
    }
  }

  /// The hub says the menu was saved (here it may be the 86 board too): the list is read behind the one
  /// that is up, and where it says something else the button that reads it again is marked. Nothing in the
  /// list moves for it. A read that fails says nothing: the button says what is wrong when it is pressed.
  Future<void> _hear() async {
    final shown = _list;
    if (shown == null || _reading) return; // (nothing is up yet: the read that is out brings the newest)
    final ask = _asked;
    try {
      final list = await widget.api.priceChanges(widget.token);
      if (!mounted || ask != _asked) return;
      final news = _mark(list) != _mark(shown);
      if (news != _news) setState(() => _news = news);
    } on ApiException {
      return;
    }
  }

  Future<void> _print(PriceSave save) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _printing.add(save.save));
    String said;
    try {
      final own = widget.api.settings.billPrinter;
      final at = await widget.api.printPriceChanges(widget.token, save.save, printer: own.isEmpty ? null : own);
      said = at.isEmpty ? 'The prices are printing' : 'The prices are printing at $at';
    } on ApiException catch (err) {
      said = switch (err.status) {
        401 || 403 => priceChangesHourOver,
        null when err.unsure => tookTooLong(err, may: 'The prices may still have printed', again: 'printing')!,
        null => 'The hub is not answering: nothing was printed',
        _ => (err.detail?['message'] as String?) ?? 'Could not print: ${err.message}',
      };
    }
    if (!mounted) return;
    setState(() => _printing.remove(save.save));
    messenger.say(SnackBar(key: const ValueKey('prices-printed'), content: Text(said)));
  }

  /// What could not be done, in a box to read and close: the hub's own words where it has some.
  Future<void> _refused(String title, String words) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('price-changes-refused'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      title: Text(title),
      // (as wide as the app's boxes are, on a desk too: left to themselves the words take the window's width)
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(child: Text(words, key: const ValueKey('price-changes-refused-words'))),
      ),
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
    ),
  );

  /// Puts the old prices of [save] back (price_changes_back.dart). Asked in a box that lists every price
  /// that would go back, and the hub is told the menu's revision and the prices as that box listed them,
  /// so it puts exactly those on the menu or nothing. Its answer is the list from then on, the new save
  /// first. Nothing is asked of the hub while the editor behind holds changes nobody saved, of a hub that
  /// says no revision (it is from before this), of the start of a stretch of days whose end still waits,
  /// nor where no price would go back: each says why in a box.
  Future<void> _putBack(PriceSave save) async {
    final revision = _list?.revision, prices = save.backs;
    if (widget.unsaved?.call() ?? false) return _refused(pricesBackUnsavedTitle, pricesBackUnsaved);
    if (revision == null) return _refused(pricesBackRefused, pricesBackOldHub);
    if (save.ends case final ends?) return _refused(pricesBackRefused, endsByItselfWords(ends, _now));
    if (prices.isEmpty) return _refused(pricesBackRefused, pricesBackNothing);
    if (!await askPutBack(context, save: save) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _putting = save.save);
    try {
      final done = await widget.api.putPricesBack(widget.token, save.save, revision: revision, prices: prices);
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      setState(() {
        _putting = null;
        _show(done.list);
      });
      messenger.say(SnackBar(key: const ValueKey('prices-put-back'), content: Text(putBackSaid(done.prices))));
      widget.onPutBack?.call();
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _putting = null);
      // (a menu saved meanwhile, a save that is gone from the list: the hub's list says it)
      if (backReadsAgain(err)) unawaited(_read());
      await _refused(pricesBackRefused, notPutBack(err, hourOver: priceChangesHourOver));
    }
  }

  /// "Today at 9:05 AM", "Tue Dec 8 at 9:05 AM": when a save was made.
  String _when(PriceSave save) {
    final at = save.at;
    if (at == null) return 'Save ${save.save}';
    final day = saveDayWords(at, _now);
    return '$day at ${TimeOfDay.fromDateTime(at).format(context)}';
  }

  /// The lines of the list as it stands: every save's heading, and under an open one what it changed. The
  /// names the prices stand under are the paper's: a category, the dishes that are gone from the menu, the
  /// options by their group.
  List<_Line> _lines(PriceChanges list) {
    final lines = <_Line>[];
    for (final (index, save) in list.saves.indexed) {
      final underPrices = index > 0 && _open.contains(list.saves[index - 1].save);
      lines.add(_Head(save, first: index == 0, underPrices: underPrices));
      if (!_open.contains(save.save)) continue;
      lines.add(_Print(save));
      var n = 0;
      for (final (category, sizes) in save.byCategory) {
        lines.add(_Title(save, n++, category ?? 'No longer on the menu'));
        lines.addAll([for (final size in sizes) _Price(save, n++, size.listed, size.prices)]);
      }
      for (final (group, options) in save.byGroup) {
        lines.add(_Title(save, n++, group == null ? 'Options no longer on the menu' : 'Options: $group'));
        lines.addAll([for (final option in options) _Price(save, n++, option.option, option.prices)]);
      }
    }
    return lines;
  }

  /// How far the lines under a save stand in: under its words, clear of its arrow.
  static const _in = 44.0;

  Widget _line(BuildContext context, _Line line) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final save = line.save;
    final id = save.save;
    switch (line) {
      case _Head(:final first, :final underPrices):
        final open = _open.contains(id);
        return Column(
          key: ValueKey('price-save:$id'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // (the last price of the save before it does not stand on the line between the two)
            if (underPrices) const SizedBox(height: 10),
            if (!first) const Divider(height: 1),
            InkWell(
              key: ValueKey('price-save-row:$id'),
              onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      FoldArrow(
                        out: open,
                        size: 20,
                        color: scheme.primary,
                        semanticLabel: open ? 'Close' : 'Its prices',
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_when(save), key: ValueKey('price-save-when:$id'), style: theme.textTheme.titleMedium),
                            Text(
                              '${savedByWords(save, _now)} · ${wentWords(save.up, save.down)}',
                              key: ValueKey('price-save-says:$id'),
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      case _Print():
        final sending = _printing.contains(id), putting = _putting == id;
        const wheel = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
        return Padding(
          key: ValueKey('price-save-print-line:$id'),
          padding: const EdgeInsets.fromLTRB(_in, 0, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            // (side by side, and one under the other where a small phone has no room for both)
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                // (while it is asked for, the wheel turns where the button's sign was: the button is as wide)
                FilledButton.tonalIcon(
                  key: ValueKey('price-save-print:$id'),
                  onPressed: sending ? null : () => _print(save),
                  icon: sending ? wheel : const Icon(Icons.print_outlined, size: 18),
                  label: const Text('Print'),
                ),
                // (it is there under every save, and says in a box why where it puts nothing back: a
                // button that came and went with what the menu has would move the lines under it)
                FilledButton.tonalIcon(
                  key: ValueKey('price-save-back:$id'),
                  onPressed: _putting != null || _reading ? null : () => _putBack(save),
                  icon: putting ? wheel : const Icon(Icons.undo, size: 18),
                  label: const Text(pricesBackButton),
                ),
              ],
            ),
          ),
        );
      case _Title(:final n, :final words):
        return Padding(
          key: ValueKey('price-save-line:$id:$n'),
          padding: const EdgeInsets.fromLTRB(_in, 10, 16, 2),
          child: Text(
            words.toUpperCase(),
            style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 0.6),
          ),
        );
      case _Price(:final n, :final what, :final prices):
        return Padding(
          key: ValueKey('price-save-line:$id:$n'),
          padding: const EdgeInsets.fromLTRB(_in, 0, 16, 0),
          child: ReportLine(what, prices),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = _list;
    final Widget body;
    if (_stopped case final words?) {
      body = NotRead(
        key: ValueKey(_old ? 'price-changes-old' : 'price-changes-stopped'),
        older: _old,
        words: words,
        onAgain: _read,
      );
    } else if (list == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else if (list.saves.isEmpty) {
      body = const MiddleWords(
        key: ValueKey('price-changes-none'),
        icon: Icons.sell_outlined,
        words:
            'No price has changed yet. Once new prices are saved, each price that changed is listed here, '
            'with what it was and what it is.',
      );
    } else {
      final lines = _lines(list);
      body = ListView.builder(
        key: const ValueKey('price-changes-list'),
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: lines.length + 1,
        itemBuilder: (context, n) => n == 0
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  priceChangesNote,
                  key: const ValueKey('price-changes-note'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              )
            : _line(context, lines[n - 1]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Prices that changed'),
        actions: [
          IconButton(
            key: const ValueKey('price-changes-refresh'),
            tooltip: _news ? 'Prices were saved since: read again' : 'Read again',
            onPressed: _reading ? null : _read,
            // The news is a mark on the button: it lies over the button and takes no room, so a save made
            // at another terminal moves nothing here. In the colour of a count, not of trouble.
            icon: Badge(
              key: const ValueKey('price-changes-news'),
              isLabelVisible: _news,
              backgroundColor: scheme.primary,
              child: const Icon(Icons.refresh),
            ),
          ),
        ],
      ),
      body: ReadingColumn(child: body),
    );
  }
}
