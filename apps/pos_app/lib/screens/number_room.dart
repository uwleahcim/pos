import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'words_room.dart';

// A number too wide for the box it is typed in is not cut with dots, as words are: the box shows the end of it.
// "15" with "min" beside it read "5 min" on a phone with large type, and "120" showed no more than its "20" on
// every screen. So a small box for a number is as wide as its longest number is at the size of type the device
// is set to, and gives it the room that a box for words keeps empty at its sides (docs/how-much-fits.md).

/// What a box that holds a short number and no more keeps empty around it. Less at its sides than a box for
/// words does ([InputDecorationTheme.contentPadding]).
const numberInside = EdgeInsets.symmetric(horizontal: 8, vertical: 12);

/// How wide a box with [numberInside] is for [number], the longest it is made for, to stand in it whole with
/// [unit] beside it; [least] where that is more.
double numberWide(BuildContext context, {String number = '000', String unit = '', double least = 58}) {
  final style = Theme.of(context).textTheme.bodyLarge; // what is typed, and its unit
  // the line around the box keeps 4 more at each side; the mark that says where the next digit goes, 3
  final empty = numberInside.horizontal + 2 * 4 + 3;
  return math.max(least, (wordsWide(context, number, style) + wordsWide(context, unit, style) + empty).ceilToDouble());
}

/// How wide a box is whose [label] stands in it whole while it is empty; [least] where that is more.
double labelWide(BuildContext context, String label, {double least = 0}) => math.max(
  least,
  (wordsWide(context, label, Theme.of(context).textTheme.bodyLarge) + 2 * (14 + 4) + 3).ceilToDouble(),
);
