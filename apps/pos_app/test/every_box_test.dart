import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';

/// The boxes, sheets and pages that open from the screens of `every_look.dart`, opened by a tap as a finger
/// opens them and drawn (docs/one-look.md, "Every screen is drawn in every look and size"). It fails on
/// anything Flutter reports while it draws, and on a box that does not open any more: each one says which
/// words must stand on the screen ([Scene.shows]).
///
/// Four looks, and not the fourteen of `every_look_test.dart`: a box is as wide as its words or its own
/// most, so a tablet on its side and a narrow window show nothing a phone and an upright tablet did not. The
/// questions (`every_question.dart`) in one of them; `words_whole_test.dart` draws them where there is the least room.
void main() {
  /// Draws [which]; the places of `lib/` that made the boxes on the screen go into [made], and of those the ones that
  /// cannot scroll into [stiff].
  Future<void> sweep(
    WidgetTester tester,
    Iterable<Scene> which,
    ThemeData theme,
    Look look,
    String kept, {
    Set<String>? made,
    Set<String>? stiff,
  }) async {
    final found = <String, List<String>>{};
    for (final scene in which) {
      final reported = await draw(
        tester,
        scene,
        theme,
        look,
        drawn: () async {
          final boxes = _onTheScreen();
          made?.addAll(boxes.map(_madeAt));
          stiff?.addAll(boxes.where(_isStiff).map(_madeAt));
        },
      );
      if (reported.isNotEmpty) found[scene.name] = reported;
    }
    keep(kept, found);
    expect(found, isEmpty, reason: listed(found));
  }

  group('every box opens and draws with nothing reported', () {
    for (final look in [smallPhone, tabletUp, macWide]) {
      testWidgets(look.name, (tester) => sweep(tester, boxes, PosTheme.light(), look, 'boxes, ${look.name}'));
    }

    // how a box is laid out goes by high contrast too, whose lines are thicker
    testWidgets('phone, dark with high contrast, and no box of the app is missing', (tester) async {
      final made = <String>{}, stiff = <String>{};
      await sweep(
        tester,
        [...boxes, ...questions, ...scenes.where((scene) => scene.then != null)],
        PosTheme.dark(highContrast: true),
        phone,
        'boxes, phone, high contrast',
        made: made,
        stiff: stiff,
      );
      expect(
        _inTheCode().difference(made),
        isEmpty,
        reason:
            'nothing opens the box made there: put a scene that does on the list `boxes` (test/every_box.dart) or '
            '`questions` (test/every_question.dart)',
      );
      // Words in a box that cannot scroll are cut at its foot where there is too little room for them (a phone on its
      // side), and nothing says so (docs/how-much-fits.md, "Above a phone's keyboard").
      expect(stiff, isEmpty, reason: 'a box that cannot scroll: `scrollable: true`');
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('each has a name of its own and says what it shows, and the lists are as long as they were', () {
      final all = [...boxes, ...questions];
      expect({for (final box in all) box.name}, hasLength(all.length));
      expect([
        for (final box in all)
          if (box.shows == null) box.name,
      ], isEmpty);
      expect(boxes.length, greaterThanOrEqualTo(115));
      expect(questions.length, greaterThanOrEqualTo(68));
    });
  });
}

/// The boxes on the screen (and the [Dialog] that an [AlertDialog] makes of itself).
List<Element> _onTheScreen() => [
  for (final kind in [AlertDialog, Dialog, SimpleDialog]) ...find.byType(kind).evaluate(),
];

/// Where a box was made ("screens/pay_dialog.dart:141").
String _madeAt(Element box) {
  final said = InspectorSerializationDelegate(service: WidgetInspectorService.instance);
  final at = box.toDiagnosticsNode().toJsonMap(said)['creationLocation']! as Map<String, Object?>;
  return '${(at['file']! as String).split('/lib/').last}:${at['line']}';
}

/// Whether nothing in a box that asks or tells something can be scrolled. (One with a line to type in always has
/// something that can, the line: `under_the_keyboard_test.dart` looks at those.)
bool _isStiff(Element box) => switch (box.widget) {
  AlertDialog(content: != null, scrollable: false) =>
    find
        .descendant(of: find.byElementPredicate((it) => it == box), matching: find.byType(Scrollable))
        .evaluate()
        .isEmpty,
  _ => false,
};

/// Where in `lib/` a box is made.
Set<String> _inTheCode() {
  final box = RegExp(r'(?<![A-Za-z])(AlertDialog|SimpleDialog|Dialog)\(');
  return {
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart'))
        for (final (n, line) in file.readAsLinesSync().indexed)
          if (line.contains(box) && !line.trimLeft().startsWith('//'))
            '${file.path.replaceAll(r'\', '/').substring('lib/'.length)}:${n + 1}',
  };
}
