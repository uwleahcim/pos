import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';

/// The sample papers the hub's own code laid out (backend/tests/contract/golden_layouts.json, held to that
/// code by backend/tests/contract/test_golden_layouts.py). The hub lays out every paper; the editor of the
/// layouts draws a sample itself before the hub's answer comes ([buildInstantPreview]), which is a second
/// copy of the hub's samples and of its renderer. It is held to the same papers here, so the two cannot
/// drift apart unseen: a change on either side that the other does not follow turns one of the two suites
/// red. What the papers leave out, and why, is said at the top of the hub's test.
Map<String, dynamic> golden() {
  var dir = Directory.current;
  while (true) {
    final file = File('${dir.path}/backend/tests/contract/golden_layouts.json');
    if (file.existsSync()) return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (dir.parent.path == dir.path) throw StateError('golden_layouts.json is not above ${Directory.current.path}');
    dir = dir.parent;
  }
}

List<Map<String, dynamic>> rows(Object? list) => [for (final row in list as List) (row as Map).cast<String, dynamic>()];

/// What the paper view draws of a step (lib/screens/paper_view.dart), by the names the step has there, so
/// that a step the hub wrote and a step this app made are compared as they are seen: a line that is large
/// because it says `big` and one that says the size `large` are the same line. Null for a step the paper
/// view draws nothing of (a cut, a beep, the drawer).
Map<String, dynamic>? drawn(PaperStep step) => switch (step.kind) {
  'paper' => {'paper': step.columns},
  'line' => {
    'line': step.text,
    'size': step.effectiveSize,
    'align': step.effectiveAlign,
    if (step.bold) 'bold': true,
    if (step.invert) 'invert': true,
  },
  'cols' => {
    'left': step.text,
    'right': step.right,
    'size': step.effectiveSize,
    if (step.bold) 'bold': true,
    if (step.invert) 'invert': true,
  },
  'rule' => {'rule': step.ruleStyle},
  'feed' => {'feed': step.count},
  // (the dots are not compared: this app draws a stand-in until the hub's own come)
  'barcode' => {'barcode': step.sym, 'says': step.text, 'size': step.graphicSize, 'align': step.effectiveAlign},
  'bitmap' => {
    'bitmap': step.bits,
    'width': step.gridWidth,
    'height': step.gridHeight,
    'size': step.graphicSize,
    'align': step.effectiveAlign,
  },
  'grid' => {
    'grid': [
      for (final cell in step.cells) {'flex': cell.flex, if (cell.invert) 'invert': true, 'steps': page(cell.steps)},
    ],
    'border': step.border,
    'valign': step.valign,
    'gap': step.gap,
    'padding': step.padding,
  },
  'box' => {
    'box': page(step.steps),
    'style': step.ruleStyle,
    'margin': step.margin,
    'padding': step.padding,
    if (step.invert) 'invert': true,
  },
  _ => null,
};

List<Map<String, dynamic>> page(List<PaperStep> steps) => [for (final step in steps) ?drawn(step)];

/// Where two papers differ, a line each: what only this app draws (`here`) and what only the hub does
/// (`hub`), in the order of the paper. Empty when they are the same paper.
List<String> differences(List<List<PaperStep>> ours, List<List<PaperStep>> theirs) {
  final out = <String>[];
  if (ours.length != theirs.length) out.add('${ours.length} pages here and ${theirs.length} on the hub');
  for (var p = 0; p < ours.length && p < theirs.length; p++) {
    final here = [for (final step in page(ours[p])) jsonEncode(step)];
    final hub = [for (final step in page(theirs[p])) jsonEncode(step)];
    // (the longest run of steps both have, by the usual table, so one missing line is one difference)
    final same = List.generate(here.length + 1, (_) => List.filled(hub.length + 1, 0));
    for (var i = here.length - 1; i >= 0; i--) {
      for (var j = hub.length - 1; j >= 0; j--) {
        same[i][j] = here[i] == hub[j]
            ? same[i + 1][j + 1] + 1
            : (same[i + 1][j] >= same[i][j + 1] ? same[i + 1][j] : same[i][j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < here.length || j < hub.length) {
      if (i < here.length && j < hub.length && here[i] == hub[j]) {
        i++;
        j++;
      } else if (j < hub.length && (i == here.length || same[i][j + 1] >= same[i + 1][j])) {
        out.add('page ${p + 1}  hub: ${hub[j++]}');
      } else {
        out.add('page ${p + 1} here: ${here[i++]}');
      }
    }
  }
  return out;
}

/// What a paper says, word by word in the order it is read: the words of each line, the left of two columns
/// before the right, the cells of a row from left to right.
List<String> words(List<PaperStep> steps) => [
  for (final step in steps)
    ...switch (step.kind) {
      'line' => step.text.split(RegExp(r'\s+')),
      'cols' => '${step.text} ${step.right}'.split(RegExp(r'\s+')),
      'grid' => [for (final cell in step.cells) ...words(cell.steps)],
      'box' => words(step.steps),
      _ => const <String>[],
    },
].where((word) => word.isNotEmpty).toList();

void main() {
  final examples = golden();
  final logos = [for (final logo in rows(examples['logos'])) LayoutLogo.fromJson(logo)];

  List<List<PaperStep>> hubs(Map<String, dynamic> paper) => [
    for (final steps in paper['pages'] as List) [for (final step in rows(steps)) PaperStep.fromJson(step)],
  ];

  group('a sample paper is drawn here as the hub lays it out', () {
    for (final layout in rows(examples['layouts'])) {
      test(layout['name'] as String, () {
        final profile = LayoutProfile.fromJson((layout['profile'] as Map).cast<String, dynamic>());
        final wrong = [
          for (final paper in rows(layout['papers']))
            for (final line in differences(
              buildInstantPreview(profile, logos, scenario: paper['kind'] as String?),
              hubs(paper),
            ))
              'the sample of ${paper['kind'] ?? 'its own kind'}, $line',
        ];
        expect(wrong, isEmpty);
      });
    }
  });

  group('a profile nobody changed says here what the hub prints', () {
    // The hub prints these by the renderer from before the layouts (two columns where the layout has a row
    // of cells), so the steps are not the same; the words are, in the same order.
    for (final layout in rows(examples['unchanged'])) {
      test(layout['name'] as String, () {
        final profile = LayoutProfile.fromJson((layout['profile'] as Map).cast<String, dynamic>());
        for (final paper in rows(layout['papers'])) {
          final kind = paper['kind'] as String?;
          final ours = buildInstantPreview(profile, logos, scenario: kind);
          final theirs = hubs(paper);
          expect(ours.length, theirs.length, reason: 'the pages of the sample of $kind');
          for (var p = 0; p < ours.length; p++) {
            expect(words(ours[p]), words(theirs[p]), reason: 'page ${p + 1} of the sample of $kind');
          }
        }
      });
    }
  });

  test('the papers are there to be compared', () {
    final papers = [for (final layout in rows(examples['layouts'])) ...rows(layout['papers'])];
    expect(papers.length, greaterThan(30));
    expect(rows(examples['unchanged']).length, 4);
    // (a step this file does not know how the paper view draws would be compared as nothing at all)
    const known = {
      'paper',
      'line',
      'cols',
      'rule',
      'feed',
      'barcode',
      'bitmap',
      'grid',
      'box',
      'cut',
      'beep',
      'drawer',
    };
    void check(List<PaperStep> steps) {
      for (final step in steps) {
        expect(known, contains(step.kind));
        for (final cell in step.cells) {
          check(cell.steps);
        }
        check(step.steps);
      }
    }

    for (final paper in papers) {
      hubs(paper).forEach(check);
    }
  });
}
