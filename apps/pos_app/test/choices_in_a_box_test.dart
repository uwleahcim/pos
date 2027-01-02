import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/menu_panel.dart' show ChoiceGrid, ChoiceTile;
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'look_leftovers_test.dart' show whole;
import 'pin_no_hub_test.dart' show deviceLetters;

/// A grid that holds choices alone, in a box or a sheet, has tiles as tall as a heading and two lines of a name
/// (docs/how-much-fits.md, "A choice's tile is short in a box"). As tall as a dish's they were half empty: the
/// owner, 2026-10-29, "device screen space is a premium". In the letters a device draws.
void main() {
  setUpAll(deviceLetters);

  /// How tall a choice's tile is in type of the usual size.
  const tall = 78.0;

  /// The words of the tiles on the screen that are cut short, each as its tile says it.
  List<String> cut(WidgetTester tester) => [
    for (final words in find.descendant(of: find.byType(ChoiceTile), matching: find.byType(RichText)).evaluate())
      if (words.renderObject case final RenderParagraph words when !whole(words)) words.text.toPlainText(),
  ];

  const asked = [
    "a dish's options",
    'comp three dishes',
    'what goes in the bag',
    'why a dish is voided',
    "a delivery's details",
  ];
  for (final name in asked) {
    testWidgets('$name: every tile is as tall as its words, and none is cut', (tester) async {
      final scene = [...boxes, ...scenes].firstWhere((scene) => scene.name == name);
      for (final look in [phone, smallPhone, tabletUp, macWide]) {
        final reported = await draw(
          tester,
          scene,
          PosTheme.light(),
          look,
          drawn: () async {
            expect(find.byType(ChoiceGrid), findsWidgets, reason: look.name);
            for (final tile in find.byType(ChoiceTile).evaluate()) {
              expect(tile.size!.height, moreOrLessEquals(tall * look.type), reason: look.name);
            }
            expect(cut(tester), isEmpty, reason: look.name);
          },
        );
        expect(reported, isEmpty, reason: look.name);
      }
    });
  }

  testWidgets("the kitchen's four words for a choice are one row on a phone, lit or not", (tester) async {
    final options = boxes.firstWhere((scene) => scene.name == "a dish's options");
    Rect word(String code) => tester.getRect(find.byKey(ValueKey('instruction:$code')));
    for (final look in [phone, const (name: 'a narrow phone', size: Size(360, 780), type: 1.0)]) {
      final reported = await draw(
        tester,
        options,
        PosTheme.light(),
        look,
        drawn: () async {
          for (final lit in [null, 'side']) {
            if (lit != null) {
              await tester.tap(find.byKey(ValueKey('instruction:$lit')));
              await rest(tester);
            }
            final row = word('no');
            for (final code in ['extra', 'side', 'light']) {
              expect(word(code).top, row.top, reason: '$code on ${look.name}, lit: $lit');
            }
            expect(row.height, greaterThanOrEqualTo(44), reason: 'for a finger');
          }
        },
      );
      expect(reported, isEmpty, reason: look.name);
    }
  });

  testWidgets('a name of two lines is whole in a tile that is lit, has a price and can be taken off', (tester) async {
    for (final type in [1.0, 1.3, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = type;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 340 * type,
                child: ChoiceGrid(
                  children: [
                    for (final lit in [true, false])
                      ChoiceTile(
                        groupLabel: 'Platter',
                        name: 'Crab rangoon with sweet sauce',
                        priceLabel: '+1.00',
                        available: true,
                        selected: lit,
                        onTap: () {},
                        onRemove: lit ? () {} : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final names = find.text('Crab rangoon with sweet sauce');
      expect(names, findsNWidgets(2));
      expect(tester.getSize(names.first).height, greaterThan(20 * type), reason: 'one line at $type');
      expect(cut(tester), isEmpty, reason: '$type');
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  });
}
