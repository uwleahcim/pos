import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the app says to the people at the restaurant is spelled as in the United States: "favorite", "color",
/// "organization", "recognized". (The guides and the code's own names keep the spelling they have.)

/// British spellings of words a restaurant's screens use. "Cancelled" is written with one l and with two in the
/// United States, and stays.
final british = RegExp(
  r'\b\w*(?:colour|favour|flavour|honour|labour|neighbour|behaviour|organis|recognis|realis|apologis|customis|'
  r'summaris|synchronis|authoris|catalogue|programme|cheque|grey|licence|travell|labell|enrolment|takeaway|'
  r'postcode)\w*',
  caseSensitive: false,
);

/// The words in quotes on [line] of a file, but not a name the hub and the app call something by ("favourites").
Iterable<String> said(String line) sync* {
  if (line.trimLeft().startsWith('//')) return;
  for (final quoted in RegExp(
    r"'((?:[^'\\]|\\.)*)'"
    r'|"((?:[^"\\]|\\.)*)"',
  ).allMatches(line)) {
    // (what stands in a sentence out of the code: ${exempt.organisation})
    final words = (quoted.group(1) ?? quoted.group(2)!).replaceAll(RegExp(r'\$(\{[^}]*\}?|\w+)'), '');
    if (words.contains(' ') || words.startsWith(RegExp('[A-Z]'))) yield words;
  }
}

void main() {
  test('every screen is spelled as in the United States', () {
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final (number, line) in file.readAsLinesSync().indexed)
            for (final words in said(line))
              if (british.hasMatch(words)) '${file.path}:${number + 1}: $words',
    ]..sort();
    expect(found, isEmpty);
  });

  test('the scan reads what is said, and not what something is called', () {
    expect(said("Text('Favourite dishes'),").where(british.hasMatch), ['Favourite dishes']);
    expect(said("label: 'Organisation',").where(british.hasMatch), ['Organisation']);
    expect(said("json['favourites'], // a colour").where(british.hasMatch), isEmpty);
    expect(said(r"'Tax exempt for ${exempt.organisation}'").where(british.hasMatch), isEmpty);
    expect(said("/// a 'colour' of its own").where(british.hasMatch), isEmpty);
  });
}
