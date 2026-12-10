import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/allergies.dart';
import 'package:pos_app/words.dart';

/// Whether [text] holds half of a surrogate pair: a first half with no second after it, or a second with
/// no first before it. That is no text, and no database keeps it.
bool halved(String text) {
  final units = text.codeUnits;
  for (var at = 0; at < units.length; at++) {
    final first = units[at] >= 0xD800 && units[at] <= 0xDBFF;
    final second = units[at] >= 0xDC00 && units[at] <= 0xDFFF;
    if (first && (at + 1 == units.length || units[at + 1] < 0xDC00 || units[at + 1] > 0xDFFF)) return true;
    if (second && (at == 0 || units[at - 1] < 0xD800 || units[at - 1] > 0xDBFF)) return true;
  }
  return false;
}

void main() {
  group('words cut to a length', () {
    test('a text that fits is handed back as it is', () {
      const note = 'no oyster sauce';
      expect(identical(cut(note, 80), note), isTrue);
      expect(cut('', 80), '');
      expect(cut('x' * 80, 80), 'x' * 80);
    });

    test('letters are counted as the hub counts them: an emoji is one, though Dart holds it as two', () {
      expect(cut('x' * 200, 80), 'x' * 80);
      expect(cut('🥜' * 200, 80), '🥜' * 80);
      expect(cut('汉' * 200, 80), '汉' * 80);
      // 79 letters and an emoji are 80 letters to the hub and 81 units to Dart: it fits, emoji and all
      expect(cut('${'a' * 79}🥜', 80), '${'a' * 79}🥜');
      expect(cut('${'a' * 80}🥜', 80), 'a' * 80);
    });

    test('a character of several letters is kept whole or left out whole', () {
      expect(cut('${'a' * 79}🇺🇸', 80), 'a' * 79); // a flag is two
      expect(cut('${'a' * 78}🇺🇸', 80), '${'a' * 78}🇺🇸');
      expect(cut('${'a' * 79}👍🏽', 80), 'a' * 79); // a thumb and its skin tone
      expect(cut('${'a' * 77}👨‍👩‍👧', 80), 'a' * 77); // a family is five: three people and what joins them
      expect(cut('${'a' * 79}é', 80), 'a' * 79); // a letter and its accent
    });

    test('no length cuts a text through a character', () {
      const text = 'Linda 🥜🇺🇸 no 👍🏽 oyster 👨‍👩‍👧 sauce é 汉字 😀';
      for (var most = -1; most <= text.length + 1; most++) {
        final kept = cut(text, most);
        expect(halved(kept), isFalse, reason: 'cut to $most');
        expect(kept.runes.length, lessThanOrEqualTo(most < 0 ? 0 : most));
        expect(text.startsWith(kept), isTrue);
      }
      expect(cut(text, 0), '');
      expect(cut(text, -3), '');
    });

    test('what the old cut left of an emoji is what this is about', () {
      final note = '${'a' * 79}😀';
      final old = note.substring(0, 80);
      expect(halved(old), isTrue);
      expect(jsonEncode(old), contains(r'\ud83d')); // what a hub on PostgreSQL could not keep
      expect(halved(cut(note, 80)), isFalse);
    });
  });

  group("an allergy's note", () {
    test('ends with a whole character, whatever was typed at the limit of the box', () {
      expect(Allergy.cleanNote('${'a' * 79}😀'), '${'a' * 79}😀');
      expect(Allergy.cleanNote('${'a' * 80}😀'), 'a' * 80);
      expect(Allergy.cleanNote('${'a' * 79}🇺🇸'), 'a' * 79);
      expect(Allergy.cleanNote('  no   oyster sauce  '), 'no oyster sauce');
      final long = Allergy.cleanNote('severe 🥜 ' * 40);
      expect(long.runes.length, lessThanOrEqualTo(allergyNoteMax));
      expect(halved(long), isFalse);
      expect(jsonEncode(const Allergy(note: 'x').toOp()), isNot(contains(r'\ud')));
      expect(jsonEncode(Allergy.fromJson({'note': '${'a' * 79}😀 and more'}).toOp()), isNot(contains(r'\ud')));
    });
  });
}
