import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

// How much room words take, asked before they are placed: what is said where, and how much of it, goes by the room
// there is and the size of type the device is set to (docs/how-much-fits.md, "Words are whole").

/// How wide [words] are on one line in [style], at the size of type the device is set to.
double wordsWide(BuildContext context, String words, TextStyle? style) => wordsSize(context, words, style).width;

/// How wide and how tall [words] are on one line in [style], at the size of type the device is set to.
Size wordsSize(BuildContext context, String words, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  return size;
}

/// How wide a column is in which each of [words] stands whole on one line in [style], and no narrower than [least]:
/// the sums at the end of a report's rows, which are a day's or a year's.
double columnWide(BuildContext context, Iterable<String> words, TextStyle? style, {double least = 0}) =>
    words.fold(least, (most, said) => math.max(most, wordsWide(context, said, style).ceilToDouble()));

/// Whether [words] stand whole on up to [lines] lines of [room] in [style], with no word broken in the middle, and no
/// taller than [tall].
bool wordsStand(
  BuildContext context,
  String words,
  TextStyle? style, {
  required double room,
  required int lines,
  double tall = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  )..layout();
  // (asked before the words are laid out in the room: there a word too wide for it is broken, and none is wide)
  var whole = painter.minIntrinsicWidth <= room;
  if (whole) {
    painter.layout(maxWidth: room);
    whole = !painter.didExceedMaxLines && painter.height <= tall;
  }
  painter.dispose();
  return whole;
}

/// The first of [forms], the longest first, that stands on one line in [room]; the last where none does.
String firstThatFits(BuildContext context, List<String> forms, TextStyle? style, double room) =>
    forms.firstWhere((words) => wordsWide(context, words, style) <= room, orElse: () => forms.last);

/// How tall the tallest of [forms] is in [style] where a line may be [wide], and none may take more than [lines]: the
/// room kept for words that become other words by themselves, so that nothing under them moves when they do.
double tallestOf(BuildContext context, Iterable<String> forms, TextStyle? style, double wide, {int? lines}) {
  var tallest = 0.0;
  for (final words in forms) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: lines,
      ellipsis: lines == null ? null : '…',
    )..layout(maxWidth: wide);
    tallest = math.max(tallest, painter.height);
    painter.dispose();
  }
  return tallest;
}

/// How tall [lines] lines of words are in [style], at the size of type the device is set to: the room kept
/// for words that may come to take that many, so that nothing under them moves when they do.
double linesTall(BuildContext context, int lines, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: List.filled(lines, '').join('\n'), style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  )..layout();
  final tall = painter.height;
  painter.dispose();
  return tall;
}
