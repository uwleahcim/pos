import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/keeps_its_taps.dart';
import 'package:pos_app/screens/row_with_button.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show Look;
import 'gray_buttons.dart';
import 'look_leftovers_test.dart' show device;
import 'pin_no_hub_test.dart' show deviceLetters;

/// A row that says something and ends in a button of words (docs/how-much-fits.md, "A row of a list"): the button
/// goes under the words where it would leave them too little. "This screen is not enrolled" had 80 beside Enroll on a
/// phone of 320 with large type, and took 21 lines of a word or two (until 2026-12-29).
void main() {
  setUpAll(deviceLetters);

  const says =
      'Not enrolled: the hub knows this screen by its name alone. The hub still takes calls from every screen; a '
      'manager turns the rule on under Location, Screens.';

  var pressed = 0;

  Future<({Rect row, Rect words, double room, Rect button, int lines})> stands(
    WidgetTester tester,
    Look look, {
    bool tonal = false,
  }) async {
    device(tester, look);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              RowWithButton(
                key: const ValueKey('row'),
                leading: const Icon(Icons.shield_outlined),
                title: const Text('This screen is not enrolled'),
                says: const Text(says),
                button: 'Take back',
                buttonKey: const ValueKey('button'),
                tonal: tonal,
                onPressed: () => pressed++,
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final words = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(says), matching: find.byType(RichText)),
    );
    final line = words.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: says.length));
    return (
      row: tester.getRect(find.byKey(const ValueKey('row'))),
      words: tester.getRect(find.text(says)),
      room: words.constraints.maxWidth,
      button: tester.getRect(find.byKey(const ValueKey('button'))),
      lines: {for (final box in line) box.top.round()}.length,
    );
  }

  // (a filled button is 16 wider, which is what puts it under the words on the narrower phone)
  for (final (look, plain, filled) in const <(Look, bool, bool)>[
    ((name: 'a phone', size: Size(390, 844), type: 1.0), false, false),
    ((name: 'a narrower phone', size: Size(360, 780), type: 1.0), false, true),
    ((name: 'an iPad', size: Size(820, 1180), type: 1.3), false, false),
    ((name: 'a phone with large type', size: Size(390, 844), type: 1.3), true, true),
    ((name: 'the smallest phone', size: Size(320, 568), type: 1.0), true, true),
    ((name: 'the smallest phone with large type', size: Size(320, 568), type: 1.3), true, true),
  ]) {
    for (final (tonal, under) in [(false, plain), (true, filled)]) {
      testWidgets('the button stands ${under ? 'under' : 'beside'} the words on ${look.name}'
          '${tonal ? ', a filled one too' : ''}', (tester) async {
        final at = await stands(tester, look, tonal: tonal);
        if (under) {
          expect(at.button.top, greaterThanOrEqualTo(at.words.bottom));
          expect(at.room, at.row.width - 16 - (24 + 16) - 24, reason: 'the whole width');
        } else {
          expect(at.button.left, greaterThanOrEqualTo(at.words.right));
        }
        expect(at.room, greaterThanOrEqualTo(128 * look.type), reason: 'what the words keep at the least');
        expect(at.row.contains(at.button.topLeft) && at.row.contains(at.button.bottomRight), isTrue);
        expect(at.row.right - at.button.right, moreOrLessEquals(24, epsilon: 0.01), reason: 'where such a row ends');
        expect(at.lines, lessThan(11));

        pressed = 0;
        await tester.tapAt(at.button.center);
        expect(pressed, 1);
      });
    }
  }

  // Where the button has room, the row is the one it was: a row of the same list without a button under it.
  testWidgets('beside the words the button is what a row has at its end', (tester) async {
    const look = (name: 'a phone', size: Size(390, 844), type: 1.0);
    final at = await stands(tester, look);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ListTile(
                key: const ValueKey('row'),
                leading: const Icon(Icons.shield_outlined),
                title: const Text('This screen is not enrolled'),
                subtitle: const Text(says),
                trailing: TextButton(key: const ValueKey('button'), onPressed: () {}, child: const Text('Take back')),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.getRect(find.byKey(const ValueKey('row'))), at.row);
    expect(tester.getRect(find.text(says)), at.words);
    expect(tester.getRect(find.byKey(const ValueKey('button'))), at.button);
  });

  // Put back, pressed again while the hub was still asked, was gray, and the tap went on to the row: the party's page
  // came up over the list (until 2026-12-29).
  testWidgets('a tap on the button is never one on the row, not while it is gray either', (tester) async {
    device(tester, (name: 'a phone', size: const Size(390, 844), type: 1.0));
    var opened = 0;
    Future<void> row(VoidCallback? onPressed) => tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: RowWithButton(
            title: const Text('Okafor'),
            says: const Text('No-show · Amy'),
            button: 'Put back',
            buttonKey: const ValueKey('button'),
            onPressed: onPressed,
            onTap: () => opened++,
          ),
        ),
      ),
    );
    pressed = 0;
    await row(() => pressed++);
    await tester.tap(find.byKey(const ValueKey('button')));
    expect((pressed, opened), (1, 0));

    await row(null);
    await tester.tap(find.byKey(const ValueKey('button')));
    expect((pressed, opened), (1, 0), reason: 'gray, it takes the tap and does nothing');

    await tester.tap(find.text('Okafor'));
    expect((pressed, opened), (1, 1), reason: 'the rest of the row is what it was');
  });

  testWidgets('what lies between two buttons of a row is theirs too', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: InkWell(
            onTap: () => opened++,
            child: const KeepsItsTaps(
              child: Row(
                children: [
                  TextButton(onPressed: null, child: Text('Seat')),
                  SizedBox(key: ValueKey('between'), width: 40, height: 40),
                  TextButton(onPressed: null, child: Text('Cancel')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('between')), warnIfMissed: false); // (an empty box draws nothing)
    expect(opened, 0);
  });

  // (`draw` asks it of every page and box, so what it finds has to be what it is said to be)
  testWidgets('a gray button that would hand its tap on is known', (tester) async {
    Future<List<String>> on(Widget button) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Card(
              child: InkWell(onTap: () {}, child: button),
            ),
          ),
        ),
      );
      return grayOnWhatIsTapped(tester);
    }

    const gray = TextButton(onPressed: null, child: Text('Put back'));
    expect(await on(gray), ['gray, "Put back" hands its tap on to what it lies on']);
    expect(await on(const IconButton(tooltip: 'Move up', onPressed: null, icon: Icon(Icons.keyboard_arrow_up))), [
      'gray, "Move up" hands its tap on to what it lies on',
    ]);
    expect(await on(const ActionChip(label: Text('Rules'), onPressed: null)), hasLength(1));
    expect(await on(const KeepsItsTaps(child: gray)), isEmpty);
    expect(await on(TextButton(onPressed: () {}, child: const Text('Put back'))), isEmpty);
    expect(await on(const Chip(label: Text('Until 5 PM'))), isEmpty, reason: 'no button, it is words of the card');
  });

  test('no row of the app has a button of words at its end but through it', () {
    final without = <String>[];
    var rows = 0;
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.endsWith('row_with_button.dart')) continue;
      final source = file.readAsStringSync();
      for (final row in RegExp(r'\bListTile\(').allMatches(source)) {
        var end = row.end;
        for (var open = 1; open > 0; end++) {
          open += switch (source[end]) {
            '(' => 1,
            ')' => -1,
            _ => 0,
          };
        }
        rows++;
        final said = source.substring(row.start, end);
        final button = RegExp(r'trailing:[^,(]*\b(Text|Filled|Outlined|Elevated)Button\b').firstMatch(said);
        if (button != null) without.add('${file.path}: ${button[0]}');
      }
    }
    expect(rows, greaterThan(80));
    expect(without, isEmpty);
  });
}
