import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/menu_panel.dart' show ChoiceTile;
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show Look, longDish, longDishZh, phone, smallPhone;
import 'how_much_fits_test.dart' show category, largeType, menuOf, pumpMenu;
import 'look_leftovers_test.dart' show key, phoneLarge, smallUsual;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'words_whole_test.dart' show notWhole;

/// A dish's tile on the menu, which every dish of an evening is rung in with (docs/how-much-fits.md, "A dish's tile").
/// Until 2027-01-01 it was as tall as its width asked and no more: on the smallest phone 19 of the restaurant's 539
/// dishes were cut short ("Bean Curd with Assorted Vegetab…"), with large type 239, and the other name of a dish that
/// asks for something had no room at all. In the letters a device draws them in: a test's own are twice as wide.
void main() {
  setUpAll(deviceLetters);

  /// The restaurant's own longest, a word of thirteen letters, and one that is called in a word.
  const names = [
    ('Sliced Chicken with Assorted Vegetables', '素菜雞'),
    ('Bean Curd with Vegetable Soup (for two)', '蔬菜豆腐湯'),
    ('Hong Kong Style Jumbo Shrimp (House)', '椒鹽大蝦'),
    ('Chardonnay, Chateau Ste. Michelle', null),
    ('Complementary Ice Cream', '冰淇淋'),
    ('Ramune', '彈珠汽水'),
  ];

  /// The menu on [look] with a category of those dishes open; every other one of them asks for something when tapped.
  /// Their numbers have four signs, as the restaurant's wines have, and a price is a gift certificate's at the most.
  Future<void> up(
    WidgetTester tester,
    Look look, {
    bool chinese = false,
    ValueListenable<int>? onTheCheck,
    List<(String, String?)> names = names,
  }) async {
    await pumpMenu(
      tester,
      menuOf([
        {
          ...category('all', 'Dishes'),
          'entries': [
            for (final (n, (name, second)) in names.indexed)
              <String, dynamic>{
                'entry_id': 'd$n',
                'number': 'W01$n',
                'item': 'D$n',
                'name': name,
                'second_name': ?second,
                'variants': [
                  {
                    'variant_id': 'D$n:r',
                    'name': 'Regular',
                    'price': n.isEven ? '100.00' : '12.95',
                    'status': 'available',
                  },
                ],
                'has_options': n.isEven,
                'needs_choice': n.isEven,
              },
          ],
        },
        category('more', 'More', dishes: 1),
      ]),
      size: look.size,
      type: look.type,
      chinese: chinese,
      onTheCheck: onTheCheck,
    );
    await tester.tap(key('s:all'));
    await tester.pumpAndSettle();
  }

  Finder tile(int n) => key('e:d$n:D$n');
  Rect at(WidgetTester tester, int n) => tester.getRect(tile(n));

  /// Every dish one after another, as the list is scrolled to it.
  Future<void> each(WidgetTester tester, void Function(int n) look) async {
    for (var n = 0; n < names.length; n++) {
      await tester.ensureVisible(tile(n));
      await tester.pumpAndSettle();
      look(n);
    }
  }

  // (a phone of 412 has three tiles side by side, and one of 390 two)
  const wider = (name: 'a phone of 412', size: Size(412, 915), type: 1.0);
  const widerLarge = (name: 'a phone of 412 with large type', size: Size(412, 915), type: 1.3);
  for (final look in [phone, phoneLarge, wider, widerLarge, smallUsual, smallPhone]) {
    for (final chinese in [false, true]) {
      testWidgets('says both names of a dish whole${chinese ? ', Chinese first' : ''}: ${look.name}', (tester) async {
        await up(tester, look, chinese: chinese);
        final cut = <String>[];
        await each(tester, (n) {
          for (final (kind, words) in notWhole(tester, inside: tile(n))) {
            cut.add('$kind: $words');
          }
        });
        expect(cut, isEmpty);
      });
    }
  }

  // (of W010, a dozen of them on the check, a phone of 412 with large type showed the W)
  testWidgets('its number, how many of it are on the check and its price stand whole side by side', (tester) async {
    final many = ValueNotifier(12);
    addTearDown(many.dispose);
    final cut = <String>[];
    for (final look in [phone, phoneLarge, wider, widerLarge, smallUsual, smallPhone]) {
      await up(tester, look, onTheCheck: many);
      await each(tester, (n) {
        for (final (kind, words) in notWhole(tester, inside: tile(n))) {
          cut.add('${look.name}: $kind: $words');
        }
        Finder says(String words) => find.descendant(of: tile(n), matching: find.text(words));
        Finder pill(String words) => find.ancestor(of: says(words), matching: find.byType(Container)).first;
        final at = tester.getRect(tile(n)), number = tester.getRect(says('W01$n'));
        final row = [
          number,
          for (final words in ['12×', n.isEven ? '100.00' : '12.95']) tester.getRect(pill(words)),
        ];
        final drawn = number.width / tester.getSize(says('W01$n')).width; // (smaller, all three alike)
        for (final (one, next) in [(row[0], row[1]), (row[1], row[2])]) {
          final between = (next.left - one.right) / drawn;
          if (between < 3.99) cut.add('${look.name}: $between between two of them');
        }
        if (row[0].left < at.left + 8.99 || row[2].right > at.right - 8.99) cut.add('${look.name}: over the edge');
      });
      await tester.pumpWidget(const SizedBox());
    }
    expect(cut, isEmpty);
  });

  testWidgets('has its number over its names and its price at the other side, as large as ever', (tester) async {
    await up(tester, phone);
    Finder says(String words) => find.descendant(of: tile(0), matching: find.text(words));
    final number = tester.getRect(says('W010')), price = tester.getRect(says('100.00'));
    expect(number.left, tester.getRect(says(names[0].$1)).left);
    expect(at(tester, 0).right - price.right, closeTo(number.left - at(tester, 0).left + 7, 0.01), reason: 'its pill');
    expect((number.size, price.size), (tester.getSize(says('W010')), tester.getSize(says('100.00'))));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('is as tall as its width asks, and never lower than its words need', (tester) async {
    Future<double> tall(Look look) async {
      await up(tester, look);
      final tall = at(tester, 0).height;
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      return tall;
    }

    // 1.55 times as wide as tall: 180 on a phone of 390, 145 on one of 320
    expect(await tall(phone), closeTo(180 / 1.55, 0.01));
    expect(await tall(smallUsual), closeTo(145 / 1.55, 0.01));
    // three across: 124 wide, which asks for 80
    expect(await tall(wider), 92);
    const fine = (name: 'a phone of 412 with letters smaller than usual', size: Size(412, 915), type: 0.85);
    expect(await tall(fine), 92, reason: 'a finger is as large as ever');
    // and as the letters grow, the words' share of it grows with them
    expect(await tall(smallPhone), closeTo(18 + 74 * 1.3, 0.01));
    expect(await tall(phoneLarge), closeTo(180 / 1.55, 0.01), reason: 'room enough as it is');
  });

  // (the sign of how many of it there are was a point taller than the price beside it)
  testWidgets('says them in the same place and as large once the dish is on the check', (tester) async {
    final many = ValueNotifier(0);
    addTearDown(many.dispose);
    for (final look in [phone, wider, widerLarge, smallPhone]) {
      many.value = 0;
      await up(tester, look, onTheCheck: many);
      Finder name(int n) => find.descendant(of: tile(n), matching: find.text(names[n].$1));
      final before = [
        for (final n in [0, 1, 2]) tester.getRect(name(n)),
      ];
      // (where the line has no room for all three they are drawn smaller together, as said above)
      List<Rect> ends() => [
        for (final words in ['W010', '100.00'])
          tester.getRect(find.descendant(of: tile(0), matching: find.text(words))),
      ];
      final were = ends();
      many.value = 12;
      await tester.pumpAndSettle();
      expect(find.descendant(of: tile(0), matching: find.text('12×')), findsOneWidget);
      if (look == phone) expect(ends(), were, reason: 'its number and its price too');
      expect(
        [
          for (final n in [0, 1, 2]) tester.getRect(name(n)),
        ],
        before,
        reason: look.name,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a category of three words is whole where three tiles stand side by side, open or shut', (tester) async {
    for (final look in [wider, widerLarge, smallPhone]) {
      await pumpMenu(
        tester,
        menuOf([
          category('apps', 'Appetizers', dishes: 2),
          category('sushi', 'Sushi & Sashimi Entrees', dishes: 21),
          category('house', 'House Specials', dishes: 2),
        ]),
        size: look.size,
        type: look.type,
      );
      double large() => tester
          .renderObject<RenderParagraph>(
            find.descendant(of: key('s:sushi'), matching: find.text('Sushi & Sashimi Entrees')),
          )
          .text
          .style!
          .fontSize!;
      expect(notWhole(tester, inside: key('s:sushi')), isEmpty, reason: look.name);
      final shut = large();
      await tester.tap(key('s:sushi'));
      await tester.pumpAndSettle();
      expect(key('menu-back'), findsOneWidget);
      expect(notWhole(tester, inside: key('s:sushi')), isEmpty, reason: '${look.name}, open');
      expect(large(), shut, reason: look.name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('and so is one that stands among dishes', (tester) async {
    const name = 'Vegetarian Appetizers Selection';
    for (final look in [wider, widerLarge, smallPhone]) {
      // (a menu of one category shows what is in it at once, its dishes beside its categories)
      await pumpMenu(
        tester,
        menuOf([
          category('lunch', 'Lunch', dishes: 2, holds: [category('veg', name, dishes: 21)]),
        ]),
        size: look.size,
        type: look.type,
      );
      expect(find.text('Lunch 0'), findsOneWidget, reason: 'its dishes stand beside it');
      expect(notWhole(tester, inside: key('s:veg')), isEmpty, reason: look.name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('A choice of a dish, in the tray under the menu,', () {
    /// One of a size that is counted, [wide] across in letters that are [type] of the usual size.
    Future<void> size(
      WidgetTester tester, {
      required double wide,
      required double type,
      bool selected = false,
      String heads = 'Size · 12 left',
      String? briefer,
      String? price = '24.95',
    }) async {
      largeType(tester, type);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: wide,
              height: 18 + 74 * type,
              child: ChoiceTile(
                groupLabel: heads,
                briefer: briefer,
                name: 'Quart',
                priceLabel: price,
                available: true,
                selected: selected,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // (on the smallest phone with large type they touched: "Size · 2 left24.95")
    testWidgets('has room between what heads it and its price', (tester) async {
      for (final (wide, type) in [(145.0, 1.3), (124.0, 1.0), (180.0, 1.3)]) {
        await size(tester, wide: wide, type: type);
        final price = find.ancestor(of: find.text('24.95'), matching: find.byType(Container)).first;
        final gap = tester.getRect(price).left - tester.getRect(find.text('Size · 12 left')).right;
        expect(gap, greaterThanOrEqualTo(4), reason: '$wide across, letters of $type');
      }
    });

    // (a phone with large type cut "Kappa Maki · Sauce on th…" on all of its tiles)
    testWidgets('says which dish it is asked of where there is no room for more', (tester) async {
      for (final (wide, type, says) in [
        (180.0, 1.0, 'Kappa Maki · Sauce on the side'),
        (180.0, 1.3, 'Kappa Maki'),
        (124.0, 1.0, 'Kappa Maki'),
      ]) {
        const heads = 'Kappa Maki · Sauce on the side';
        await size(tester, wide: wide, type: type, heads: heads, briefer: 'Kappa Maki', price: null);
        expect(find.text(says), findsOneWidget, reason: '$wide across, letters of $type');
        expect(notWhole(tester), isEmpty);
      }
    });

    // (beside one that costs more, or has run out, the others began 3 higher)
    testWidgets('has its name as high with a price as without one', (tester) async {
      for (final type in [1.0, 1.3]) {
        List<double> at() => [
          for (final words in ['Size · 12 left', 'Quart']) tester.getTopLeft(find.text(words)).dy,
        ];
        await size(tester, wide: 180, type: type);
        final withOne = at();
        await size(tester, wide: 180, type: type, price: null);
        expect(at(), withOne, reason: 'letters of $type');
      }
    });

    testWidgets('keeps its words where they are as it is picked', (tester) async {
      List<Offset> at() => [
        for (final words in ['Size · 12 left', 'Quart']) tester.getTopLeft(find.text(words)),
        tester.getTopRight(find.text('24.95')),
      ];
      await size(tester, wide: 145, type: 1);
      final before = at();
      await size(tester, wide: 145, type: 1, selected: true);
      expect(at(), before);
    });
  });

  testWidgets('the sign of a dish that asks for something takes nothing of its names', (tester) async {
    await up(tester, smallUsual);
    final sign = find.descendant(of: tile(0), matching: find.byIcon(Icons.tune));
    expect(find.descendant(of: tile(1), matching: find.byIcon(Icons.tune)), findsNothing);
    // in the corner, and not under the names
    expect(tester.getRect(sign).bottomRight, at(tester, 0).bottomRight - const Offset(9, 9));
    final second = tester.getRect(find.text('素菜雞'));
    expect(second.bottom, greaterThan(tester.getRect(sign).top), reason: 'beside it, on one line');
    expect(second.right, lessThanOrEqualTo(tester.getRect(sign).left));
    // nor under the last line of a long one: on a phone read in Chinese that is the English name
    await tester.pumpWidget(const SizedBox());
    await up(tester, smallUsual, chinese: true);
    final english = tester.getRect(find.text(names[0].$1));
    expect(english.bottom, greaterThan(tester.getRect(sign).top));
    expect(english.right, lessThanOrEqualTo(tester.getRect(sign).left));
  });

  testWidgets('the smaller name takes a second line where the tile has room for it', (tester) async {
    int lines(String words) {
      final drawn = tester.renderObject<RenderParagraph>(find.text(words));
      return {
        for (final box in drawn.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: words.length)))
          box.top.round(),
      }.length;
    }

    await up(tester, phone, chinese: true);
    expect(lines(names[0].$1), 2);
    expect(lines(names[5].$1), 1);
  });

  testWidgets('a smaller name that is too long for the tile ends in dots before it is too small to read', (
    tester,
  ) async {
    // (names of every length, so that some are just too long, and would fit if they were drawn smaller still)
    final longer = [for (var n = 20; n < longDish.length; n += 2) longDish.substring(0, n).trim()];
    for (final (look, least) in [(wider, 0.85), (smallUsual, 0.85), (widerLarge, 0.7)]) {
      await up(tester, look, chinese: true, names: [for (final name in longer) (name, longDishZh)]);
      final sizes = <double>{};
      var cut = 0;
      for (final (n, name) in longer.indexed) {
        await tester.ensureVisible(tile(n));
        await tester.pumpAndSettle();
        final drawn = tester.renderObject<RenderParagraph>(find.descendant(of: tile(n), matching: find.text(name)));
        sizes.add(drawn.text.style!.fontSize! / 11.5);
        if (drawn.didExceedMaxLines) cut += 1;
      }
      expect(sizes.reduce(math.min), closeTo(least, 0.001), reason: look.name);
      expect(cut, greaterThan(0), reason: look.name);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
