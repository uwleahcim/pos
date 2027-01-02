import 'package:material_ui/material_ui.dart';

import 'words_room.dart';

/// The sizes that words with too little room are drawn in, of the one they have with room, down to [OneLine.least].
const _sizes = [1.0, 0.95, 0.9, 0.85, 0.8, 0.75, OneLine.least];

/// How [words] are drawn so that they stand whole on up to [lines] lines of [room], with no word broken in the middle
/// and no taller than [tall]: in [style], or smaller by as little as it takes, down to [least] of it. Where that does
/// not do either, as small as that on as many lines as there is room for, and cut with dots after them.
({TextStyle style, int lines}) drawnWithin(
  BuildContext context,
  String words,
  TextStyle style, {
  required double room,
  required int lines,
  double tall = double.infinity,
  double least = OneLine.least,
}) {
  TextStyle at(double size) => size == 1 ? style : style.copyWith(fontSize: style.fontSize! * size);
  for (final size in _sizes.where((size) => size >= least)) {
    final whole = wordsStand(context, words, at(size), room: room, lines: lines, tall: tall);
    if (whole) return (style: at(size), lines: lines);
  }
  final smallest = at(least), line = wordsSize(context, words, smallest).height;
  return (style: smallest, lines: tall.isFinite ? (tall / line).floor().clamp(1, lines) : lines);
}

/// Words on one line that are drawn smaller where the line is too short for them, and cut with dots only where they
/// would be too small to read ([least]).
///
/// It is for words with no second line: a page's name in its bar, what heads a small tile. Words of a sentence that
/// can be said shorter are (`firstThatFits`), and a name on a row goes on in a second line
/// (docs/how-much-fits.md, "Words are whole"). The line is as tall as it is with room, so nothing under it moves.
class OneLine extends StatelessWidget {
  const OneLine(this.words, {super.key, this.style, this.shorter});

  final String words;

  /// What is said in their place where they would be cut: "Menu" for "Menu editor".
  final String? shorter;

  /// Over the style of what it stands in, as a [Text]'s is.
  final TextStyle? style;

  /// How small the words may be drawn, of the size they have with room.
  static const least = 0.7;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final drawn = DefaultTextStyle.of(context).style.merge(style);
      final said = firstThatFits(context, [words, ?shorter], drawn, box.maxWidth / least);
      final text = Text(said, style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);
      final whole = wordsSize(context, said, drawn);
      if (whole.width <= box.maxWidth) return text;
      return SizedBox(
        height: whole.height,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth / least),
            child: text,
          ),
        ),
      );
    },
  );
}

/// Words on up to two lines, or [lines] of them, that are drawn smaller where those are too short for them, a word of
/// theirs would be broken in the middle, or the tile is too low for all of them: what a small tile is called. Cut with
/// dots only where they would be too small to read ([OneLine.least]).
class FewLines extends StatelessWidget {
  const FewLines(this.words, {super.key, this.lines = 2, this.style, this.textAlign});

  final String words;
  final int lines;
  final TextAlign? textAlign;

  /// Over the style of what they stand in, as a [Text]'s is.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final it = drawnWithin(
        context,
        words,
        DefaultTextStyle.of(context).style.merge(style),
        room: box.maxWidth,
        lines: lines,
        tall: box.maxHeight,
      );
      return Text(words, style: it.style, textAlign: textAlign, maxLines: it.lines, overflow: TextOverflow.ellipsis);
    },
  );
}

/// What is written on a chip, drawn smaller where the chip has too little room for it: a station, a category or a
/// person has the name a restaurant gave it, and a chip lets the words that are too long for it fade out at its edge.
/// (A chip asks for the size of its words before it knows its own room, so [OneLine] cannot stand on one.)
class OnAChip extends StatelessWidget {
  const OnAChip(this.words, {super.key, this.style});

  final String words;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(words, style: style),
  );
}
