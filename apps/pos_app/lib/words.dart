/// Words cut to a length, between two characters and never through one (the audit of 2026-12-09, "A note
/// cut through an emoji").
///
/// A Dart string is counted in UTF-16 units, and an emoji is two of them or more. `substring(0, 80)` of a
/// note whose eightieth unit is the first half of an emoji leaves that half at the end, and half of an
/// emoji is no text: no database keeps it. A hub that had not yet learned to take it out answered such a
/// step of an order with an error every time, and the screen sent nothing else until it was taken.
///
/// So whatever a person typed, or a service sent, is cut to its length here and nowhere by `substring`.
library;

import 'package:characters/characters.dart';

/// [text] with no more than [most] letters as the hub counts them, whole characters only.
///
/// The hub counts code points: a letter is one, most emoji are one, a flag or an emoji with a skin tone
/// is several. A character is what a person sees as one, and it is kept whole or left out whole, so
/// the cut may come out a little shorter than [most]. A text that fits is handed back as it is.
String cut(String text, int most) {
  if (text.length <= most) return text; // never more code points than units
  final kept = StringBuffer();
  var count = 0;
  for (final character in text.characters) {
    count += character.runes.length;
    if (count > most) break;
    kept.write(character);
  }
  return kept.toString();
}
