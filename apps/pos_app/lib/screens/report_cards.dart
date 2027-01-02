import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../sales_report.dart' show Change;
import 'grow_in.dart';
import 'theme.dart';
import 'unbroken_text.dart';
import 'words_room.dart';

/// What every report is built of (docs/reports-look.md): a page of cards that uses the width it has, the
/// figures a report opens with on tiles of their own, and how far a figure is from the one before as a tag.
/// The rows inside a card are [ReportLine] (span_report.dart), as they were.

/// One part of a report, on a card: its heading and its rows. Every report's parts are this card, the one
/// Today has had from the start.
class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.children, this.head = 12, this.foot = 12});

  final List<Widget> children;

  /// The room over its first line: less over a heading a button makes taller, so that the heading stands
  /// level with the one of the card beside it.
  final double head;

  /// The room under its last line: less under a button, which brings room of its own.
  final double foot;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: EdgeInsets.fromLTRB(14, head, 14, foot),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );
}

/// The name of a report's part with what it came to at its right, at the top of its [ReportCard]. Where that leaves
/// the name less than two lines need (a long sum in large type on a small phone), what it came to stands under it: a
/// name never breaks in the middle of a word.
class ReportHeading extends StatelessWidget {
  const ReportHeading(this.title, {super.key, this.total = '', this.note = ''});

  final String title;
  final String total;

  /// Quieter words before the total: of how many it is ("3 dishes").
  final String note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleLarge;
    final sum = style?.copyWith(fontFeatures: PosTheme.tabular);
    final quiet = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: LayoutBuilder(
        builder: (context, box) {
          final name = Text(title, style: style);
          if (note.isEmpty && total.isEmpty) return Row(children: [Expanded(child: name)]);
          final beside = _besides.horizontal;
          final figures = [
            if (note.isNotEmpty) beside + wordsWide(context, note, quiet),
            if (total.isNotEmpty) wordsWide(context, total, sum),
          ];
          final wide = figures.reduce((a, b) => a + b);
          // (a total of many figures is written smaller rather than cut, with the note before it)
          final cameTo = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (note.isNotEmpty)
                  Padding(
                    padding: _besides,
                    child: Text(note, style: quiet),
                  ),
                if (total.isNotEmpty) Text(total, maxLines: 1, style: sum),
              ],
            ),
          );
          return wordsStand(context, title, style, room: box.maxWidth - wide, lines: 2)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: name),
                    cameTo,
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    name,
                    Align(alignment: AlignmentDirectional.centerEnd, child: cameTo),
                  ],
                );
        },
      ),
    );
  }

  /// The room round the note, between the name and the total.
  static const _besides = EdgeInsets.only(left: 8, right: 10, bottom: 3);
}

/// A report's page: what heads it ([lead]) across the top, then its cards, in one column on a phone and in
/// two where the screen is wide enough for two columns a line of figures still reads across. Which card
/// stands in which column is said by the report, never worked out from how tall the cards are, so a figure
/// that changes moves no card to the other side (docs/nothing-shifts.md). On a narrow screen [second]
/// follows [first], or the cards stand in the order [single] gives where that is another one. [foot] closes
/// the page across its width.
class ReportPage extends StatelessWidget {
  const ReportPage({
    super.key,
    this.listKey,
    this.controller,
    this.lead = const [],
    required this.first,
    this.second = const [],
    this.columns = false,
    this.single,
    this.foot = const [],
  });

  final Key? listKey;
  final ScrollController? controller;
  final List<Widget> lead;
  final List<Widget> first;
  final List<Widget> second;

  /// Whether the page keeps two columns' width while [second] has nothing: a report whose days can leave it empty
  /// stays under the buttons that pick them ([ReportTop]), and none of it moves as another day is picked.
  final bool columns;

  /// The cards of both columns in the order one column has them, where that is not [first] then [second].
  final List<Widget>? single;
  final List<Widget> foot;

  /// From this width on there are two columns.
  static const wideFrom = 840.0;

  /// A single column is never wider than this: a figure further from its words is not read with them.
  static const columnAtMost = 640.0;

  static const _gap = 12.0;

  /// Whether a page this wide has two columns.
  static bool isWide(double width) => width >= wideFrom;

  /// How wide a page is drawn in a screen [width] wide: two columns' worth where it has two ([columns]) and
  /// the screen has the room, one column's otherwise.
  static double widthIn(double width, {bool columns = true}) => columns && isWide(width)
      ? width.clamp(0, columnAtMost * 2 + _gap + 24).toDouble()
      : width.clamp(0, columnAtMost).toDouble();

  @override
  Widget build(BuildContext context) => GrowIn(
    // (the lengths on the page grow in once, as it opens: docs/motion.md, "A length grows in once")
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = isWide(box.maxWidth) && second.isNotEmpty;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widthIn(box.maxWidth, columns: columns || second.isNotEmpty)),
            child: ListView(
              key: listKey,
              controller: controller,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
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
    ),
  );
}

/// What stands over a report's page and does not scroll with it (the buttons that pick its days): drawn
/// over the page's own edges, whichever width that is. [columns] as the page's [ReportPage.second] has any.
class ReportTop extends StatelessWidget {
  const ReportTop({super.key, required this.child, this.columns = true});

  final Widget child;
  final bool columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ReportPage.widthIn(box.maxWidth, columns: columns)),
        child: child,
      ),
    ),
  );
}

/// How far a figure is from the one before, as a tag: "up 12%" on the green of good news, "down 2%" on red,
/// "the same" and "nothing before" on a plain ground. Where more is not better or worse ([judged] false: the
/// hours worked) it is plain whichever way it went. The words say which way; the colour and the arrow only
/// repeat them.
class ChangeTag extends StatelessWidget {
  const ChangeTag(this.change, {super.key, this.judged = true, this.lessIsBetter = false});

  final Change change;
  final bool judged;

  /// Up is the worse way for this figure (a food cost).
  final bool lessIsBetter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = PosColors.of(context);
    final good = !judged || change.up == null ? null : change.up! != lessIsBetter;
    final (ground, ink) = switch (good) {
      true => (colors.fired, colors.firedText),
      false => (scheme.errorContainer, scheme.onErrorContainer),
      null => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    final sign = change.words.startsWith('up ')
        ? Icons.trending_up_rounded
        : change.words.startsWith('down ')
        ? Icons.trending_down_rounded
        : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: ground, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sign != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(sign, size: 14, color: ink),
            ),
          Flexible(
            child: Text(
              change.words,
              style: theme.textTheme.labelMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
                fontFeatures: PosTheme.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the figures a report opens with, on a tile of its own: what it is, the figure large, how far it
/// is from the one before as a tag ([ChangeTag]), and that figure before in a quieter line. The [headline]
/// one is the figure the report is about: it is larger, on the theme's colour.
class FigureTile extends StatelessWidget {
  const FigureTile({
    super.key,
    required this.label,
    required this.figure,
    this.before = '',
    this.change,
    this.judged = true,
    this.lessIsBetter = false,
    this.headline = false,
    this.warn = false,
  });

  final String label;
  final String figure;

  /// The figure is one to act on (money still owed): it is in the colour of trouble.
  final bool warn;

  /// The quieter line: the figure before, and what else there is to say of this one ("268 tables").
  final String before;
  final Change? change;
  final bool judged;
  final bool lessIsBetter;
  final bool headline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = warn
        ? scheme.error
        : headline
        ? scheme.onPrimaryContainer
        : scheme.onSurface;
    final quiet = headline ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    final moved = change != null && change!.words.isNotEmpty ? change! : null;
    // Two across on a phone, a tile is closer set: the eight figures of a report still stand on its first
    // screen (docs/how-much-fits.md).
    final close = _CloseSet.of(context);
    final large = headline
        ? (close ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
        : (close ? theme.textTheme.titleLarge : theme.textTheme.headlineSmall);
    return Container(
      padding: close ? const EdgeInsets.fromLTRB(12, 8, 12, 9) : const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: headline ? scheme.primaryContainer : theme.cardTheme.color ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: switch (theme.cardTheme.shape) {
          RoundedRectangleBorder(:final side) when side.style != BorderStyle.none => Border.fromBorderSide(side),
          _ => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnbrokenText(
            label,
            style: theme.textTheme.labelLarge?.copyWith(color: quiet, fontWeight: FontWeight.w600),
          ),
          if (!close) const SizedBox(height: 2),
          // (never wider than its tile: a long figure on a narrow tile is written smaller)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              figure,
              maxLines: 1,
              style: large?.copyWith(color: ink, fontWeight: FontWeight.w800, fontFeatures: PosTheme.tabular),
            ),
          ),
          if (moved != null || before.isNotEmpty) ...[
            SizedBox(height: close ? 3 : 6),
            Wrap(
              spacing: 8,
              runSpacing: close ? 2 : 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (moved != null) ChangeTag(moved, judged: judged, lessIsBetter: lessIsBetter),
                if (before.isNotEmpty) UnbrokenText(before, style: theme.textTheme.bodySmall?.copyWith(color: quiet)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The tiles a report opens with, side by side: two across on a phone, up to four on a wide screen, every
/// tile of a row as tall as its tallest. The rows are filled evenly (five tiles where four fit are three and
/// two, not four and one), and the tiles of a last row that is not full share its width.
class FigureTiles extends StatelessWidget {
  const FigureTiles({super.key, required this.tiles});

  final List<Widget> tiles;

  /// How many tiles stand side by side in [width] at the most.
  static int across(double width) => (width / 170).floor().clamp(2, 4);

  /// How many of [count] tiles stand in each row where [most] fit: as few rows as that takes, evenly filled.
  static int inARow(int count, int most) => count <= most ? math.max(count, 1) : (count / (count / most).ceil()).ceil();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final each = inARow(tiles.length, across(box.maxWidth));
      final close = box.maxWidth / each < 200;
      final gap = close ? 8.0 : 10.0;
      return _CloseSet(
        close: close,
        child: Column(
          children: [
            for (var from = 0; from < tiles.length; from += each)
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (n, tile) in tiles.skip(from).take(each).indexed) ...[
                        if (n > 0) SizedBox(width: gap),
                        Expanded(child: tile),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Whether the tiles under it are narrow ones, set closer.
class _CloseSet extends InheritedWidget {
  const _CloseSet({required this.close, required super.child});

  final bool close;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_CloseSet>()?.close ?? false;

  @override
  bool updateShouldNotify(_CloseSet old) => close != old.close;
}
