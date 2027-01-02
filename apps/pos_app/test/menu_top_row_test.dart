import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/second_touch.dart';
import 'package:pos_app/screens/tap_focus.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show Look, phone, smallPhone, tabletSide, tabletUp, theCheck;
import 'look_leftovers_test.dart' show key, phoneLarge;
import 'menu_in_use.dart';
import 'menu_tabs_test.dart' show tab;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'words_whole_test.dart' show notWhole;
import 'hub.dart';

/// The menus that are open and the search stand on one line over the categories (docs/menus.md, "The menus and the
/// search on one line"). On a phone three menus left the search a box that said "Number or …", in which "general tso"
/// read "neral tso", with large type nothing of what was typed; and with five menus open there was no search, and the
/// last of them ran off the screen. In the letters a device draws them in: a test's own are twice as wide.
void main() {
  setUpAll(deviceLetters);

  const small = (name: 'small phone', size: Size(320, 568), type: 1.0);
  final search = find.descendant(of: key('menu-top'), matching: find.byType(TextField));

  /// The screen of a table's check on its menu, with three menus open, or with five.
  Future<Terminal> up(WidgetTester tester, Look look, {bool more = false}) async {
    final t = await terminal(tester);
    tester.view
      ..physicalSize = look.size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = look.type;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    t.hub
      ..menu = menusAtNoon(more: more)
      ..orders.add(table('o1', {}));
    final opened = NewBoxes();
    await tester.pumpWidget(
      SecondTouch(
        opened: opened,
        child: MaterialApp(
          theme: PosTheme.light(),
          navigatorObservers: [opened],
          builder: (context, child) => TapTakesFocus(child: child!),
          home: theCheck(t),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return t;
  }

  /// The line both stand on, from the first menu's left edge to 12 from the pane's right one.
  Rect line(WidgetTester tester) => tester.getRect(key('menu-top')).deflate(12);

  TextField field(WidgetTester tester) => tester.widget<TextField>(search);
  bool typing(WidgetTester tester) => field(tester).focusNode!.hasFocus;

  /// The words typed, as they are drawn.
  RenderEditable typed(WidgetTester tester) =>
      tester.state<EditableTextState>(find.descendant(of: search, matching: find.byType(EditableText))).renderEditable;

  for (final look in const <Look>[phone, phoneLarge, small, smallPhone]) {
    group('on a ${look.name}', () {
      testWidgets('three menus are whole, and the box of the search says a whole word or none', (tester) async {
        await up(tester, look);
        for (final name in ['Lunch', 'Food', 'Drinks']) {
          expect(tab(name).hitTestable(), findsOneWidget, reason: name);
        }
        expect(notWhole(tester, inside: key('menu-top')), isEmpty);
        expect(['Search', ''], contains(field(tester).decoration!.hintText));
        final box = tester.getRect(search);
        expect(box.right, line(tester).right, reason: 'it ends the line');
        // (the menus are given the room of names all in bold letters, and only one of them is)
        final between = box.left - tester.getRect(key('menu-tabs')).right;
        expect(between, inInclusiveRange(7.99, 12), reason: 'with room between');
        expect(box.width, greaterThanOrEqualTo(48), reason: 'a finger finds it');
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('a tap in the search gives it the whole line, and what is typed is read from its first letter', (
        tester,
      ) async {
        await up(tester, look);
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(typing(tester), isTrue);
        expect(tester.getRect(search).left, line(tester).left);
        expect(tester.getRect(search).right, line(tester).right);
        expect(tab('Food').hitTestable(), findsNothing, reason: 'the menus give way to it');
        expect(field(tester).decoration!.hintText, 'Number or name');
        expect(notWhole(tester, inside: key('menu-top')), isEmpty);

        await tester.enterText(search, 'general tso');
        await tester.pumpAndSettle();
        expect(find.text("General Tso's Chicken"), findsOneWidget, reason: 'and it is found');
        expect(typed(tester).maxScrollExtent, 0);
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('what is typed is not cut at its foot', (tester) async {
        await up(tester, look);
        await tester.enterText(search, 'egg');
        await tester.pumpAndSettle();
        expect(typed(tester).size.height, greaterThanOrEqualTo(typed(tester).preferredLineHeight - 0.5));
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('five menus slide sideways, and the search stays at the end of the line', (tester) async {
        await up(tester, look, more: true);
        expect(tester.takeException(), isNull);
        expect(tester.getRect(search).right, line(tester).right);
        expect(tester.getRect(search).width, greaterThanOrEqualTo(48));
        expect(tab('Lunch').hitTestable(), findsOneWidget);
        // (their names are as large as ever: what has no room is reached with a finger, as the seats over them are)
        await tester.drag(tab('Food'), const Offset(-500, 0));
        await tester.pumpAndSettle();
        await tester.tap(tab('Late night').hitTestable());
        await tester.pumpAndSettle();
        expect(key('s:late/beer'), findsOneWidget);
        expect(tab('Late night').hitTestable(), findsOneWidget, reason: 'the menu picked stays in view');
        await tester.pumpWidget(const SizedBox());
      });
    });
  }

  testWidgets('the cross empties the box first, and closes it once it is empty', (tester) async {
    await up(tester, phone);
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'egg');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(field(tester).controller!.text, '');
    expect(typing(tester), isTrue, reason: 'ready for the next dish');
    expect(tester.getRect(search).left, line(tester).left);

    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(typing(tester), isFalse, reason: 'and the keyboard goes down');
    expect(tab('Food').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Close search'), findsNothing);
    expect(field(tester).decoration!.hintText, 'Search');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('two quick taps on the cross only empty the box', (tester) async {
    await up(tester, phone);
    await tester.enterText(search, 'egg');
    await tester.pumpAndSettle();
    final cross = tester.getCenter(find.byTooltip('Clear'));
    await tester.tapAt(cross);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tapAt(cross);
    await tester.pumpAndSettle();
    expect(field(tester).controller!.text, '');
    expect(find.byTooltip('Close search'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a category tapped under an empty box opens, and the menus are back over it', (tester) async {
    await up(tester, phone);
    await tester.tap(tab('Food'));
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.tap(key('s:food/appetizers'));
    await tester.pumpAndSettle();
    expect(find.text('Vegetable Spring Rolls (2)'), findsOneWidget);
    expect(tab('Drinks').hitTestable(), findsOneWidget);
    expect(typing(tester), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  // (no finger asks for the focus there, so it stays in the box: [TapTakesFocus])
  testWidgets('and so they are where a screen reader opens it, with the focus still in the box', (tester) async {
    await up(tester, phone);
    await tester.tap(tab('Food'));
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    final reads = tester.ensureSemantics();
    final tile = tester.getSemantics(find.descendant(of: key('s:food/appetizers'), matching: find.byType(InkWell)));
    tester.semantics.tap(find.semantics.byPredicate((node) => node.id == tile.id));
    await tester.pumpAndSettle();
    expect(find.text('Vegetable Spring Rolls (2)'), findsOneWidget);
    expect(tab('Drinks').hitTestable(), findsOneWidget);
    reads.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the line is worked out again as the window widens, its letters grow or fewer menus are open', (
    tester,
  ) async {
    await up(tester, phone);
    String says() => field(tester).decoration!.hintText!;
    double high() {
      final high = tester.getSize(key('menu-top')).height;
      expect(tester.getSize(key('menu-tabs')).height, closeTo(high - 16, 0.01), reason: 'the menus go with it');
      return high;
    }

    expect((says(), high()), ('Search', 56));
    tester.view.physicalSize = tabletUp.size;
    await tester.pumpAndSettle();
    expect((says(), high()), ('Number or name', 56));
    tester.view.physicalSize = phone.size;
    await tester.pumpAndSettle();
    expect(says(), 'Search');

    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    await tester.pumpAndSettle();
    expect(high(), greaterThan(60));
    expect(notWhole(tester, inside: key('menu-top')), isEmpty);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    await tester.pumpAndSettle();
    expect(high(), 56);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a menu that stands alone has no line to give way to', (tester) async {
    final t = await terminal(tester);
    tester.view
      ..physicalSize = smallPhone.size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final food = (menusAtNoon()['menus'] as List).cast<Map<String, dynamic>>().firstWhere((m) => m['menu'] == 'food');
    t.hub
      ..menu = {
        'revision': 0,
        'menus': [food],
      }
      ..orders.add(table('o1', {}));
    await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: theCheck(t)));
    await tester.pumpAndSettle();
    expect(field(tester).decoration!.hintText, 'Search', reason: 'its letters are that large');
    expect(tester.getRect(search).left, line(tester).left, reason: 'the whole line is its own');
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(typing(tester), isTrue);
    expect(find.byTooltip('Close search'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the menu on screen is in view where the others come back around it', (tester) async {
    final t = await up(tester, phone, more: true);
    await tester.drag(tab('Food'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(tab('Late night').hitTestable());
    await tester.pumpAndSettle();
    final all = menusAtNoon(more: true);
    Future<void> open(bool Function(Map<String, dynamic> menu) which) async {
      t.hub
        ..menu = {
          ...all,
          'menus': [
            for (final menu in (all['menus'] as List).cast<Map<String, dynamic>>())
              if (which(menu)) menu,
          ],
        }
        ..revision += 1;
      await goBy(tester, 30);
      await tester.pumpAndSettle();
    }

    await open((menu) => menu['menu'] == 'late');
    expect(key('menu-tabs'), findsNothing);
    await open((_) => true);
    expect(key('menu-tabs'), findsOneWidget);
    expect(key('s:late/beer'), findsOneWidget);
    expect(tab('Late night').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a menu that shows by half slides in whole as it is picked, at either end', (tester) async {
    await up(tester, phone, more: true);
    Rect seen() => Rect.fromLTRB(line(tester).left, 0, tester.getRect(search).left - 8, 844);
    for (final (name, by) in [('Late night', -1.0), ('Lunch', 1.0)]) {
      // (dragged until half of it shows, and tapped there)
      await tester.drag(tab('Food'), Offset(900 * by, 0));
      await tester.pumpAndSettle();
      final whole = tester.getRect(tab(name));
      await tester.drag(key('menu-tabs'), Offset(-by * (whole.width / 2 + 20), 0), warnIfMissed: false);
      await tester.pumpAndSettle();
      final half = tester.getRect(tab(name)).intersect(seen());
      expect(half.width, inInclusiveRange(1, whole.width - 1), reason: '$name shows in part');
      await tester.tapAt(half.center);
      await tester.pumpAndSettle();
      final now = tester.getRect(tab(name));
      expect((now.left >= seen().left - 0.01, now.right <= seen().right + 0.01), (true, true), reason: '$name: $now');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the menus that gave way to the search are not found by the keyboard either', (tester) async {
    await up(tester, phone);
    await tester.enterText(search, 'fingers'); // (with words in it, the line stays the search's wherever the focus is)
    await tester.pumpAndSettle();
    final menus = tester.element(find.byKey(const ValueKey('menu-tabs'), skipOffstage: false));
    bool inThem(BuildContext? at) {
      var found = false;
      at?.visitAncestorElements((one) => !(found = identical(one, menus)));
      return found;
    }

    for (final back in [true, false]) {
      for (var n = 1; n <= 12; n++) {
        if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        final at = FocusManager.instance.primaryFocus?.context;
        expect(inThem(at), isFalse, reason: 'after $n presses ${back ? 'back' : 'on'}: $at');
      }
    }
    expect(find.byKey(const ValueKey('menu-tabs')), findsNothing, reason: 'they are out of sight all the while');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the words stay while the dishes found are rung in, and so does the line', (tester) async {
    await up(tester, phone);
    await tester.enterText(search, 'fingers');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fried Chicken Fingers').first);
    await tester.pumpAndSettle();
    expect(field(tester).controller!.text, 'fingers');
    expect(tester.getRect(search).left, line(tester).left);
    expect(find.byTooltip('Clear'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Escape closes an empty box that has the line, and the screen stays', (tester) async {
    await up(tester, phone);
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(typing(tester), isFalse);
    expect(tab('Food').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final look in const <Look>[tabletUp, tabletSide]) {
    testWidgets('on a ${look.name} the search stands beside the menus, typed in or not', (tester) async {
      await up(tester, look);
      expect(field(tester).decoration!.hintText, 'Number or name');
      final box = tester.getRect(search);
      expect(box.left, greaterThan(tester.getRect(key('menu-tabs')).right));
      expect(notWhole(tester, inside: key('menu-top')), isEmpty);
      await tester.enterText(search, 'general tso');
      await tester.pumpAndSettle();
      expect(tester.getRect(search), box);
      await tester.tap(tab('Drinks'));
      await tester.pumpAndSettle();
      expect(key('s:drinks/beer'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the menus and the search are in the same places at every size a finger knows', (tester) async {
    await up(tester, phone);
    final before = tester.getRect(key('menu-tabs'));
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(tester.getRect(key('menu-tabs')), before);
    expect(tester.getSize(key('menu-top')).height, 56);
    await tester.pumpWidget(const SizedBox());
  });
}
