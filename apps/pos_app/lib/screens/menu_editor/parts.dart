part of '../menu_editor.dart';

/// What the editor has open (a dish, a category, an option group), laid out as a report is: each of its
/// parts on a card with its name at the top (`report_cards.dart`), in one column, or in two where the pane
/// has the room for two columns a row of boxes still fits across. Which card stands in which column is said
/// by the editor, never worked out from how tall the cards are, so a size added moves no card to the other
/// side (docs/nothing-shifts.md). [lead] heads the page and [foot] closes it, each across its width. It
/// does not scroll: what holds it does.
class EditorParts extends StatelessWidget {
  const EditorParts({
    super.key,
    this.lead = const [],
    required this.first,
    this.second = const [],
    this.single,
    this.foot = const [],
    this.across = false,
  });

  final List<Widget> lead;
  final List<Widget> first;
  final List<Widget> second;

  /// The cards of both columns in the order one column has them, where that is not [first] then [second].
  final List<Widget>? single;
  final List<Widget> foot;

  /// The page is two columns wide where the pane has the room, also with nothing in the second column:
  /// what closes it needs the width (an option group's options, each on one line).
  final bool across;

  /// From this width on there are two columns: each then has the room for a size's boxes on one line.
  static const twoFrom = 1280.0;

  static const _gap = 12.0;

  /// Whether a pane this wide has two columns.
  static bool isWide(double width) => width >= twoFrom;

  /// How wide the parts are drawn in a pane [width] wide: a column is never wider than a report's.
  static double widthIn(double width, {bool columns = true}) => columns && isWide(width)
      ? width.clamp(0, ReportPage.columnAtMost * 2 + _gap).toDouble()
      : width.clamp(0, ReportPage.columnAtMost).toDouble();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = isWide(box.maxWidth) && (second.isNotEmpty || across);
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widthIn(box.maxWidth, columns: wide)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...lead,
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: first)),
                    const SizedBox(width: _gap),
                    Expanded(child: Column(children: second)),
                  ],
                )
              else if (single case final cards?)
                ...cards
              else ...[
                ...first,
                ...second,
              ],
              ...foot,
            ],
          ),
        ),
      );
    },
  );
}

/// What is open, by name, at the head of its page: the name large, a quieter line under it where there is
/// something to say of it, and what stands at its end (a dish's On sale).
class _Title extends StatelessWidget {
  const _Title(this.name, {this.under = '', this.end});

  final String name;
  final String under;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: theme.textTheme.headlineSmall),
                if (under.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      under,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          ?end,
        ],
      ),
    );
  }
}

/// Boxes side by side that end at the edge of their card: as many on a line as have the room each says it
/// needs at [least], every line stretched across the card, and what does not fit on the next line. On a
/// phone a box gets a line of its own; nowhere does a line of boxes stop short of the edge or run past it.
class _Boxes extends StatelessWidget {
  const _Boxes({required this.least, required this.children});

  /// The least each place is wide. There may be more places than [children]: a place with no box in it
  /// stays empty, so that a box with no neighbour is as wide as the one over it and not as the whole card.
  final List<double> least;
  final List<Widget> children;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final lines = <List<int>>[[]];
      var used = 0.0;
      for (var i = 0; i < least.length; i++) {
        if (lines.last.isNotEmpty && used + _gap + least[i] > box.maxWidth) {
          lines.add([]);
          used = 0;
        }
        used += least[i] + (lines.last.isEmpty ? 0 : _gap);
        lines.last.add(i);
      }
      // (a line of empty places alone takes no room)
      lines.removeWhere((line) => line.every((i) => i >= children.length));
      return Column(
        children: [
          for (final (n, line) in lines.indexed)
            Padding(
              padding: EdgeInsets.only(top: n == 0 ? 0 : _gap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (at, i) in line.indexed) ...[
                    if (at > 0) const SizedBox(width: _gap),
                    Expanded(flex: least[i].round(), child: i < children.length ? children[i] : const SizedBox()),
                  ],
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// The quieter words under a part of the editor: what a choice there does.
Widget _note(BuildContext context, String words, {Key? key, double top = 8}) => Padding(
  padding: EdgeInsets.only(top: top),
  child: Text(
    words,
    key: key,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  ),
);

/// A button or a box at the start of its card's line, as wide as itself: a card's lines are stretched
/// across it, and a button that was would be as wide as the card.
Widget _left(Widget child) => Align(alignment: AlignmentDirectional.centerStart, child: child);
