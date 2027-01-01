import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart';
import 'hub.dart';
import 'look_leftovers_test.dart' show whole, widestWord;
import 'pin_no_hub_test.dart' show deviceLetters;

/// Where the parts of a line of the check stand.
typedef LineAt = ({
  Rect row,
  RenderParagraph name,

  /// The first line of the dish's name.
  Rect first,

  /// The box of its count.
  Rect box,

  /// The column its price stands in, the price's words and where they are.
  Rect column,
  RenderParagraph price,
  Rect sum,

  /// The sign of its bin; a dish taken off has none.
  Rect? bin,
});

/// A dish's line on a check (docs/how-much-fits.md, "A dish on the check"): its name has the room that the edges
/// and the gaps took, it is as tall as its words, and its count, its price and its bin stand by its first line.
/// In the letters a device draws.
void main() {
  setUpAll(deviceLetters);

  Finder part(Finder tile, String key) =>
      find.descendant(of: tile, matching: find.byWidgetPredicate((widget) => '${widget.key}'.startsWith("[<'$key")));

  /// The line of the dish whose name begins with [name].
  LineAt line(WidgetTester tester, String name) {
    final words = find.textContaining(name).first;
    final tile = find.ancestor(of: words, matching: find.byType(ListTile)).first;
    final paragraph = tester.renderObject<RenderParagraph>(words);
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: name.length));
    final price = find.descendant(of: part(tile, 'price-'), matching: find.byType(RichText)).last;
    final bin = part(tile, 'bin-');
    return (
      row: tester.getRect(tile),
      name: paragraph,
      first: boxes.first.toRect().shift(tester.getTopLeft(words)),
      box: tester.getRect(find.descendant(of: part(tile, 'qty-'), matching: find.byType(DecoratedBox)).first),
      column: tester.getRect(part(tile, 'price-')),
      price: tester.renderObject<RenderParagraph>(price),
      sum: tester.getRect(price),
      bin: bin.evaluate().isEmpty ? null : tester.getRect(find.descendant(of: bin, matching: find.byType(Icon))),
    );
  }

  /// The check of the busy evening, [changed] first, drawn at [look].
  Future<void> onCheck(
    WidgetTester tester,
    Look look,
    Future<void> Function() read, {
    void Function(Hub hub)? changed,
    ThemeData? theme,
  }) async {
    Object? thrown;
    final reported = await draw(
      tester,
      Scene(
        'a check',
        theCheck,
        fill: (hub) {
          evening(hub);
          changed?.call(hub);
        },
        service: true,
        then: checkTab,
      ),
      theme ?? PosTheme.light(),
      look,
      drawn: () async {
        try {
          await read();
        } catch (error) {
          thrown = error;
        }
      },
    );
    if (thrown case final Object error) throw error;
    expect(reported, isEmpty, reason: look.name);
  }

  Map<String, dynamic> theOrder(Hub hub) => hub.orders.firstWhere((order) => order['order_id'] == 'o1');

  testWidgets('its name has the room: no word is broken, on a small phone with large type either', (tester) async {
    for (final (look, atLeast) in [
      (phone, 210.0),
      (smallPhone, 125.0),
      (tabletUp, 135.0),
      (tabletSide, 180.0),
      (macWide, 180.0),
    ]) {
      await onCheck(tester, look, () async {
        final long = line(tester, 'Crispy Aromatic');
        expect(long.name.size.width, greaterThanOrEqualTo(atLeast), reason: look.name);
        expect(widestWord(long.name), lessThanOrEqualTo(long.name.size.width), reason: look.name);
      });
    }
  });

  testWidgets('it is as tall as its words, and never less than a finger needs', (tester) async {
    for (final look in [phone, tabletUp, tabletSide]) {
      await onCheck(tester, look, () async {
        expect(line(tester, 'Hot tea').row.height, 48, reason: 'one line on ${look.name}');
        expect(line(tester, 'Egg roll').row.height, inInclusiveRange(50, 54), reason: 'two lines on ${look.name}');
      });
    }
  });

  testWidgets('on a Mac, where a pointer points, a line of one name is 40 as before and one of two lines 46', (
    tester,
  ) async {
    await onCheck(tester, macWide, theme: PosTheme.light().copyWith(visualDensity: VisualDensity.compact), () async {
      expect(line(tester, 'Hot tea').row.height, 40);
      expect(line(tester, 'Egg roll').row.height, moreOrLessEquals(46, epsilon: 0.5));
      final tea = line(tester, 'Hot tea');
      expect(tea.sum.center.dy, moreOrLessEquals(tea.box.center.dy, epsilon: 1));
      expect(tea.bin!.center.dy, moreOrLessEquals(tea.box.center.dy, epsilon: 1));
    });
  });

  testWidgets('its count, its price and its bin stand by its first line, however long the name', (tester) async {
    for (final look in [phone, tabletUp, tabletSide]) {
      await onCheck(tester, look, () async {
        for (final name in ['Crispy Aromatic', 'Peking Duck', 'Hot tea', 'Egg roll']) {
          final at = line(tester, name);
          final why = '$name on ${look.name}';
          expect(at.sum.center.dy, moreOrLessEquals(at.first.center.dy, epsilon: 1.5), reason: 'the price: $why');
          expect(at.box.top - at.row.top, moreOrLessEquals(7, epsilon: 0.6), reason: 'the count: $why');
          expect(at.bin!.center.dy, moreOrLessEquals(at.box.center.dy, epsilon: 1), reason: 'the bin: $why');
        }
        // and the count's box begins under the first letter of the course's heading
        final heading = tester.getTopLeft(find.text('Appetizers').first);
        expect(line(tester, 'Hot tea').box.left, moreOrLessEquals(heading.dx, epsilon: 0.5), reason: look.name);
      });
    }
  });

  testWidgets('its price is whole with large type, a sum over a thousand too, and one of ten thousand', (tester) async {
    for (final look in [phone, smallPhone]) {
      await onCheck(tester, look, () async {
        final duck = line(tester, 'Peking Duck');
        expect(duck.price.text.toPlainText(), '1,200.00');
        expect(whole(duck.price), isTrue, reason: look.name);
        expect(widestWord(duck.price), lessThanOrEqualTo(duck.price.size.width + 0.5), reason: look.name);
        expect(duck.sum.left - duck.column.left, greaterThanOrEqualTo(3.5), reason: 'clear of the name');
      });
    }
    await onCheck(
      tester,
      phone,
      changed: (hub) => ((hub.check!['lines'] as List)[1] as Map<String, dynamic>)['total'] = '12000.00',
      () async {
        final duck = line(tester, 'Peking Duck');
        expect(duck.price.text.toPlainText(), '12,000.00');
        expect(widestWord(duck.price), lessThanOrEqualTo(duck.price.size.width + 0.5));
        expect(duck.sum.left, greaterThanOrEqualTo(duck.column.left + 3.5));
        expect(duck.sum.right, lessThanOrEqualTo(duck.column.right + 0.5));
      },
    );
  });

  testWidgets('a finger anywhere in the price\'s column of a line opens the comp menu', (tester) async {
    for (final look in [phone, tabletUp]) {
      for (final corner in [Alignment.topLeft, Alignment.bottomLeft, Alignment.topRight, Alignment.bottomRight]) {
        await onCheck(tester, look, () async {
          final at = line(tester, 'Hot tea');
          final reach = Rect.fromLTRB(at.column.left, at.row.top + 2, at.column.right, at.row.bottom - 2);
          expect(reach.width, greaterThanOrEqualTo(44));
          expect(reach.height, 44);
          await tester.longPressAt(corner.withinRect(reach.deflate(1)));
          await rest(tester);
          expect(find.text(' · 10.00'), findsOneWidget, reason: '$corner on ${look.name}: the menu\'s head says it');
        });
      }
    }
  });

  testWidgets('a voided dish keeps its price under the others and its name as it was', (tester) async {
    late LineAt before;
    late LineAt roll;
    await onCheck(tester, tabletUp, () async => before = line(tester, 'Peking Duck'));
    await onCheck(
      tester,
      tabletUp,
      changed: (hub) => ((theOrder(hub)['lines'] as Map)['L2'] as Map<String, dynamic>)['status'] = 'void',
      () async {
        final duck = line(tester, 'Peking Duck');
        roll = line(tester, 'Egg roll');
        expect(duck.bin, isNull);
        expect(duck.name.size, before.name.size, reason: 'its name breaks where it did');
        expect(duck.column.right, roll.column.right);
      },
    );
  });

  testWidgets('on a closed check the prices stand over the total', (tester) async {
    await onCheck(tester, phone, changed: (hub) => theOrder(hub)['status'] = 'closed', () async {
      final tea = line(tester, 'Hot tea');
      expect(tea.bin, isNull);
      expect(tea.sum.right, moreOrLessEquals(tester.getTopRight(find.text('1,293.15')).dx, epsilon: 0.5));
    });
  });
}
