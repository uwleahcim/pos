import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/home_menu.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart' show boxes;
import 'every_look.dart';
import 'look_leftovers_test.dart' show whole;
import 'pin_no_hub_test.dart' show deviceLetters;

/// The words on the tiles of the home screen's menu (docs/home-screen.md) are whole on every device: a tile's
/// name, and under it what is going on, on an evening with everything going on. Measured in the letters a
/// device draws them in.
void main() {
  setUpAll(deviceLetters);

  // What is said under a name is said in the longest of its forms that a tile has room for: two tiles stand side
  // by side on a phone, and one on the smallest with large type.
  const whenAndHowLong = ['+20 min until 10:45 PM', 'Not arriving since 10:15 PM'];
  const until = ['+20 until 10:45 PM', 'Not arriving'];
  const least = ['+20 min', 'Not arriving'];
  for (final (look, under) in [
    (phone, until),
    ((name: 'narrow phone', size: const Size(360, 640), type: 1.0), least),
    ((name: 'phone with large type', size: const Size(390, 844), type: 1.3), whenAndHowLong),
    (smallPhone, whenAndHowLong),
    (tabletUp, until),
    (tabletSide, until),
    (macWide, until),
    (macNarrow, whenAndHowLong),
  ]) {
    testWidgets('every word of the menu is whole on a ${look.name}', (tester) async {
      final said = <String>[];
      final cut = <String>[];
      final touched = <String>[];
      final reported = await draw(
        tester,
        boxes.singleWhere((box) => box.name == 'the menu of the home screen'),
        PosTheme.light(),
        look,
        drawn: () async {
          final texts = find.descendant(of: find.byType(HomeTile), matching: find.byType(RichText));
          for (final text in texts.evaluate()) {
            final paragraph = text.renderObject! as RenderParagraph;
            final words = paragraph.text.toPlainText();
            said.add(words);
            if (!whole(paragraph)) cut.add(words);
          }
          // the count on a tile's icon stands clear of the name beside it, with two figures in it too
          for (final id in ['waitlist', 'reservations']) {
            final tile = find.byKey(ValueKey('home-tile:$id'));
            final count = find.ancestor(
              of: find.descendant(of: tile, matching: find.text('10')),
              matching: find.byWidgetPredicate((box) => box is Container && box.decoration is ShapeDecoration),
            );
            final name = find.descendant(of: tile, matching: find.text(id == 'waitlist' ? 'Waitlist' : 'Reservations'));
            final room = tester.getRect(name).left - tester.getRect(count.first).right;
            if (room < 3) touched.add('$id: $room');
          }
        },
      );
      expect(reported, isEmpty);
      // (what this test is for is on the menu: the longest names, and the longest things said under one)
      expect(
        said,
        containsAll(['Closed checks', 'Shown in the list', 'Reservations', '10 to come', '10 waiting', ...under]),
      );
      expect(cut, isEmpty);
      expect(touched, isEmpty);
    });
  }
}
