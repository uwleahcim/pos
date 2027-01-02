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

/// [words] with no place to break a line in: they are written on one line, or all on the next. So is a phone number
/// that stands among other words: it is read, and dialled, in one go.
String together(String words) => words.replaceAll(' ', '\u00A0');

/// [words] whose times of day, dates and lengths of time stay in one piece where a line ends: "7:34 PM", "Nov 3, 2026"
/// and "1 h 5 min", and not "7:34" with "PM" under it (docs/one-look.md, "One clock, one way to write a day"). A row or
/// a sentence is an `UnbrokenText`, which does this as it is drawn; this is for the hint of a field and for measuring.
String unbroken(String words) => words.replaceAllMapped(_inOnePiece, (it) => together(it[0]!));

final _inOnePiece = RegExp(
  r'\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d{1,2}(?:, \d{4})?\b'
  r'|\b\d{1,2}(?::\d\d)? (?:AM|PM)\b|\b\d+ h \d+ min\b|\b\d+ (?:h|min|mi)\b',
);

/// An address or a fingerprint, which may be wider than its line: it goes on in the next one after a dot or a colon, and
/// not in the middle of a part.
String inParts(String words) => words.replaceAllMapped(RegExp('[.:]'), (it) => '${it[0]}\u200B');

/// What is said of a tag, its [last] letters: "…4f2a", on one line.
String endingIn(String last) => '…\u2060$last';

/// [words] as a line begins with them: "Yesterday 9:50 PM".
String capital(String words) => words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);

/// [words] as a sentence: a capital first, and a full stop where nothing ends it. A hub's own words for a
/// refusal start small at times and end without one: "no such item".
String sentence(String words) {
  final said = capital(words.trim());
  return said.isEmpty || RegExp(r'[.!?…]$').hasMatch(said) ? said : '$said.';
}
