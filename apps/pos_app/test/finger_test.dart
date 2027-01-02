import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// A finger needs 44 by 44, whatever is drawn in what it presses (docs/how-much-fits.md, "What a finger needs"). The
/// rows of a small question that is answered by picking one of a few ("Ask for which options?") were 36 high, one right
/// under the other, until 29 December 2026: a finger between two of them took either.
void main() {
  setUpAll(deviceLetters);

  const pickedFrom = [
    'options for a whole category',
    'which size of a dish for points',
    'which screen gets the test',
    'new prices for a day that has two sets',
    'a choice that prints at another station too',
    'what goes in a column of a ticket',
    'something added to a layout',
  ];

  for (final (scene, rows) in const [
    ('options for a whole category', 5),
    ('which size of a dish for points', 3),
    ('which screen gets the test', 2),
    ('new prices for a day that has two sets', 2),
  ]) {
    testWidgets('each answer of a small question has room for a finger: $scene', (tester) async {
      final tall = <double>[];
      final reported = await draw(
        tester,
        questions.singleWhere((it) => it.name == scene),
        PosTheme.light(),
        phone,
        drawn: () async {
          final answers = find.descendant(of: find.byType(SimpleDialog), matching: find.byType(InkWell));
          tall.addAll([for (final row in tester.renderObjectList<RenderBox>(answers)) row.size.height]);
        },
      );
      expect(reported, isEmpty);
      expect(tall, hasLength(rows));
      expect(tall.where((it) => it < 44), isEmpty, reason: '$tall');
    });
  }

  // What a box keeps at its sides gets less as the letters get larger, and its rows go from edge to edge: they stood
  // 5 further in than the title over them on a phone with large type (`outOfPlace` looks at every box for it).
  for (final look in const <Look>[phone, (name: 'phone with large type', size: Size(390, 844), type: 1.3)]) {
    testWidgets('the rows of a box begin where its title does: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      for (final scene in [
        ...questions.where((it) => pickedFrom.contains(it.name)),
        ...boxes.where((it) => pickedFrom.contains(it.name)),
      ]) {
        found[scene.name] = await draw(tester, scene, PosTheme.light(), look);
      }
      expect(found.keys, unorderedEquals(pickedFrom));
      expect({...found}..removeWhere((_, wrong) => wrong.isEmpty), isEmpty);
    });
  }

  testWidgets('the printer whose prints are shown is picked on the height of a finger', (tester) async {
    late Size pick;
    final reported = await draw(
      tester,
      scenes.singleWhere((it) => it.name == 'the print log'),
      PosTheme.light(),
      phone,
      drawn: () async => pick = tester.getSize(find.byKey(const ValueKey('log-printer'))),
    );
    expect(reported, isEmpty);
    expect(pick.height, greaterThanOrEqualTo(44));
  });

  test('an answer of a small question is a row of one kind', () {
    final bare = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path != 'lib/screens/pick_row.dart' && file.readAsStringSync().contains('SimpleDialogOption('))
          file.path,
    ];
    expect(bare, isEmpty, reason: 'a PickRow (lib/screens/pick_row.dart) is as tall as a finger needs');
  });
}
