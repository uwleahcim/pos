// How lib/print_layouts.dart is put together (review of 2026-12-06, "very large files").
//
// It was one file of 2,359 lines: what a paper layout is, everything the editor does to one, and a second
// renderer that draws a sample paper. It is now the list of its two parts, `print_layouts/model.dart` and
// `print_layouts/preview.dart`, and whatever imported it still has everything from it. The preview reads
// the model; the model knows of no paper. These tests hold it that way. What the preview draws is held to
// what the hub lays out by golden_layouts_test.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const library = 'lib/print_layouts.dart';
const folder = 'lib/print_layouts';

List<String> lines(String file) => File(file).readAsStringSync().split('\n');

/// What [file] names after [word] (`import`, `export`), as written.
List<String> named(String file, String word) {
  final naming = RegExp("^$word '([^']+)'");
  return [
    for (final line in lines(file))
      if (naming.firstMatch(line) case final found?) found[1]!,
  ];
}

void main() {
  test('print_layouts.dart hands on every file under print_layouts/, and nothing else', () {
    final there = Directory(folder).listSync(recursive: true).whereType<File>().map((f) => f.path).toSet();
    expect(there, isNotEmpty);
    expect({for (final part in named(library, 'export')) 'lib/$part'}, there);
  });

  test('print_layouts.dart declares nothing itself', () {
    final own = lines(library).where((line) => line.isNotEmpty && !line.startsWith('///')).toList();
    expect(own.where((line) => line != 'library;' && !line.startsWith("export 'print_layouts/")), isEmpty);
  });

  test('the model knows nothing of the preview, nor of a step of a paper', () {
    final reads = named('$folder/model.dart', 'import');
    expect(reads, isNot(contains('preview.dart')));
    expect(reads, isNot(contains('../print_log.dart')), reason: 'a step of a paper is lib/print_log.dart\'s');
    final code = lines('$folder/model.dart').where((line) => !line.trimLeft().startsWith('//'));
    expect(code.where((line) => line.contains('PaperStep')), isEmpty);
  });

  test('the preview reads the model, and no part reaches back through print_layouts.dart', () {
    expect(named('$folder/preview.dart', 'import'), contains('model.dart'));
    for (final part in ['model.dart', 'preview.dart']) {
      expect(named('$folder/$part', 'import'), isNot(contains('../print_layouts.dart')), reason: part);
    }
  });
}
