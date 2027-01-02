import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu.dart';
import 'expressive.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'row_card.dart';

/// How wide a row of the board is, at the least, for its button to stand beside the dish's name, in type of
/// the usual size (larger type asks for as much more): the name keeps what a row of a list keeps for its
/// words ([RowCard.leastWords]) beside a button of 96 and the 16 between the two. A phone of 390 across has
/// it, in large type too. A phone of 320 has not, nor has one of 360 in large type: there the button stands
/// under the name, at the row's end, as the step of a row of a list does (docs/how-much-fits.md, "A row of
/// a list").
const _backBeside = RowCard.leastWords + 16 + 96;

/// The 86 board for the manager: what is sold out, a dish or a choice, and when it is back; then every dish with a
/// number left, the fewest first, so what is about to run out is at the top. A row can be brought back here (a
/// number taken off leaves the dish on sale). Putting one on the board is done where it is rung: hold the dish, or
/// the choice, on the order screen.
class EightySixBoard extends StatefulWidget {
  const EightySixBoard({super.key, required this.api, this.rows, this.by});

  final PosApi api;

  /// The board as the caller already read it; read here when null.
  final List<BoardRow>? rows;

  /// Who is at the screen, by name.
  final String? by;

  /// One line on a board for a card: "2 sold out · 3 with a number left".
  static String summary(List<BoardRow> rows) {
    final out = rows.where((r) => r.soldOut).length;
    final counted = rows.length - out;
    if (rows.isEmpty) return 'Nothing is sold out, and no dish has a number left';
    return [if (out > 0) '$out sold out', if (counted > 0) '$counted with a number left'].join(' · ');
  }

  @override
  State<EightySixBoard> createState() => _EightySixBoardState();
}

class _EightySixBoardState extends State<EightySixBoard> {
  late List<BoardRow>? _rows = widget.rows;

  /// What the box says of a board that could not be read (`notRead`), while there is none to show; null
  /// while the hub is asked.
  String? _notRead;

  /// Those words, kept while the board is asked for again: the box stays as tall as it was with them, and
  /// nothing moves under the finger that pressed.
  String? _saidBefore;

  /// Why the dish last pressed was not changed, by dish: said on its own row, in place of the line that is
  /// always there (a line of its own under the list made the box taller and moved every row and Done). It
  /// goes at the next press, on any row: what it says of the hub may no longer be so.
  final _problems = <String, String>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_rows == null) _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.board();
      if (mounted) {
        setState(() {
          _rows = rows;
          _notRead = null;
        });
      }
    } on ApiException catch (err) {
      // A board that is up stays as it is; one that never came says that it could not be read.
      if (mounted && _rows == null) setState(() => _notRead = notRead(err, 'What is sold out'));
    }
  }

  /// Back on sale with no number: a sold-out dish comes back, a choice everywhere it was out, and a counted dish is
  /// no longer counted.
  Future<void> _back(BoardRow row) async {
    setState(() {
      _busy = true;
      _problems.clear();
    });
    try {
      await widget.api.set86(row.targetId, Standing.onSale, also: row.also, by: widget.by);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // the hub's own words; with no hub answering the app's ("The hub is not answering")
        _problems[row.targetId] = (err.detail?['message'] as String?) ?? err.message;
      });
      return;
    }
    if (!mounted) return;
    // The hub took the change, so the dish is off the board whatever the read that follows says.
    setState(() => _rows = [...?_rows?.where((r) => r.targetId != row.targetId)]);
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = _rows;
    // A board the hub could not give: said the house way, with the way out under it (docs/one-look.md). It
    // was a line of the program's words, and the only way on was Done and the button once more.
    Widget notReadLook(String words, {Key? key}) => NotRead(
      key: key,
      words: words,
      snug: true,
      onAgain: () {
        setState(() {
          _saidBefore = _notRead;
          _notRead = null; // reading again, and it shows
        });
        unawaited(_load());
      },
    );
    return AlertDialog(
      title: const Text('Sold out and running low'),
      content: SizedBox(
        width: 440,
        child: rows == null
            ? (_notRead != null
                  ? notReadLook(_notRead!, key: const ValueKey('board-not-read'))
                  : _saidBefore == null
                  ? const Center(heightFactor: 2, child: ExpressiveLoadingIndicator())
                  // Asked for again: the reading mark, in a box as tall as the words it stands in for. The
                  // words keep their room and nothing else: not seen, not read out, not pressed.
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        Visibility(
                          visible: false,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: notReadLook(_saidBefore!),
                        ),
                        const ExpressiveLoadingIndicator(),
                      ],
                    ))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rows.isEmpty)
                      const MiddleWords(
                        key: ValueKey('board-empty'),
                        icon: Icons.restaurant_menu,
                        words: 'Nothing is sold out, and no dish has a number left.',
                        snug: true,
                      ),
                    for (final row in rows)
                      // A long name beside the button had a few letters to a line on a small phone with
                      // large type, and broke inside its words. Reflow, not zoom: where the row is too
                      // narrow for both, the button goes under the words.
                      LayoutBuilder(
                        builder: (context, box) {
                          final beside = box.maxWidth >= MediaQuery.textScalerOf(context).scale(_backBeside);
                          final said = Text(
                            _problems[row.targetId] ??
                                (row.by == null || row.by!.isEmpty ? row.said : '${row.said} · ${row.by}'),
                            key: ValueKey('board-said:${row.targetId}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: row.soldOut || _problems.containsKey(row.targetId)
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                          );
                          final back = TextButton(
                            key: ValueKey('board-back:${row.targetId}'),
                            onPressed: _busy ? null : () => _back(row),
                            child: Text(row.soldOut ? 'Bring back' : 'No number'),
                          );
                          return ListTile(
                            key: ValueKey('board:${row.targetId}'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(row.name, style: theme.textTheme.titleSmall),
                            subtitle: beside
                                ? said
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      said,
                                      Align(alignment: AlignmentDirectional.centerEnd, child: back),
                                    ],
                                  ),
                            trailing: beside ? back : null,
                          );
                        },
                      ),
                    const SizedBox(height: 8),
                    Text(
                      'To mark a dish or a choice sold out, or to type how many are left of a dish, hold it on the '
                      'order screen. Numbers clear overnight.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(_rows), child: const Text('Done'))],
    );
  }
}
