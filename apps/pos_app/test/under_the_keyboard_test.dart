import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/faces.dart';
import 'package:pos_app/menu.dart' show CheckLine;
import 'package:pos_app/pricing.dart';
import 'package:pos_app/screens/comp_menu.dart';
import 'package:pos_app/screens/discount_sheet.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/menu_panel.dart' show ChoiceTile;
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/tag_enroll_dialog.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/time_clock_screen.dart';

import 'bags_test.dart' show linda, pencil, pumpToGo, toGoLine;
import 'costs_page_test.dart' show CostsHub;
import 'hub.dart';
import 'not_read_test.dart' show inside, sources;
import 'texts_test.dart' as texts show pumpTexts, tapKey;
import 'time_clock_test.dart' as clock show at, ms, pumpHours, shift, tapKey;

/// A phone's keyboard takes the lower part of the screen, and a box that asks for typing stands in what is
/// left above it. On a small phone with large type that is little. A box whose inside cannot scroll then
/// spills under its own buttons, or is squeezed until what is typed cannot be read, and a phone's number
/// pad has no key to put the keyboard away. Eleven of the app's boxes could not scroll
/// (docs/how-much-fits.md, "Above a phone's keyboard").

const small = Size(320, 568);
const keyboard = 216.0;
const large = 1.3;

/// The keyboard comes up over what is shown: over a quarter of a second, the phone saying how far at every
/// frame, as a device does (a line that is typed in brings itself into view at each of them).
Future<void> keyboardUp(WidgetTester tester) async {
  addTearDown(tester.view.reset);
  const frames = 15;
  for (var frame = 1; frame <= frames; frame++) {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * Curves.easeOut.transform(frame / frames));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
}

/// The app's own look on a small phone with large type.
Widget app(Widget home) => MaterialApp(
  theme: PosTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(large)),
    child: child!,
  ),
  home: home,
);

void smallPhone(WidgetTester tester) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = small;
  addTearDown(tester.view.reset);
}

/// A small phone with large type and a box over it, opened by [box] as the app opens one.
Future<void> open(WidgetTester tester, WidgetBuilder box) async {
  smallPhone(tester);
  await tester.pumpWidget(
    app(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(context: context, builder: box),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

/// Whether a finger at [point] lands on [one].
bool lands(WidgetTester tester, Finder one, Offset point) {
  final target = tester.renderObject(one);
  return tester.hitTestOnBinding(point).path.any((entry) => entry.target == target);
}

/// [line] is tapped and the keyboard rises under it. Nothing spills, and what is typed is in sight above
/// the keyboard with nobody scrolling to it: the words and the frame around them, with none of it under
/// the box's buttons or past its edge.
Future<void> typedIn(WidgetTester tester, Finder line) async {
  await tester.ensureVisible(line); // (a box taller than a small phone is scrolled to its line first)
  await tester.pumpAndSettle();
  await tester.tap(line);
  await tester.pump();
  await keyboardUp(tester);
  expect(tester.takeException(), isNull);
  final words = tester.getRect(find.descendant(of: line, matching: find.byType(EditableText)));
  expect(words.bottom + 10, lessThanOrEqualTo(small.height - keyboard), reason: 'under the keyboard');
  for (final point in [words.topCenter - const Offset(0, 10), words.center, words.bottomCenter + const Offset(0, 10)]) {
    expect(lands(tester, line, point), isTrue, reason: 'what is typed is covered at $point: it stands at $words');
  }
}

/// How many lines the words [found] stand on.
int linesOf(WidgetTester tester, Finder found) {
  final said = tester.renderObject<RenderParagraph>(found);
  final all = said.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: said.text.toPlainText().length));
  return {for (final box in all) box.top}.length;
}

/// Each of [these] is reached above the keyboard: where it is, or by scrolling to it.
Future<void> reached(WidgetTester tester, List<Finder> these) async {
  expect(tester.takeException(), isNull);
  for (final one in these) {
    await tester.ensureVisible(one);
    await tester.pumpAndSettle();
    expect(one.hitTestable(), findsOneWidget, reason: '$one');
    expect(tester.getRect(one).bottom, lessThanOrEqualTo(small.height - keyboard), reason: '$one');
  }
  expect(tester.takeException(), isNull);
}

Finder key(String name) => find.byKey(ValueKey(name));

/// A to-go order on a small phone with large type, in the app's own look, with its check shown.
Future<void> checkOf(WidgetTester tester, Map<String, dynamic> lines) async {
  final t = await pumpToGo(tester, linda(lines), size: small);
  smallPhone(tester);
  await tester.pumpWidget(
    app(OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session)),
  );
  await tester.pumpAndSettle();
  await tester.tap(theCheckTab);
  await tester.pumpAndSettle();
}

/// The line [typed] in keeps the height it has where there is room, and [button] is reached.
Future<void> wholeAndReached(WidgetTester tester, Finder typed, Finder button) async {
  final whole = tester.getSize(typed).height; // the keyboard is not up yet: there is room for all of it
  await typedIn(tester, typed);
  expect(tester.getSize(typed).height, whole);
  await reached(tester, [button]);
}

void main() {
  group('On a small phone with large type and the keyboard up, the inside of a box scrolls:', () {
    testWidgets('how much a discount takes off a dish', (tester) async {
      await terminal(tester);
      const rule = DiscountRule(code: 'manager', name: 'Manager discount', kinds: ['percent', 'amount', 'comp']);
      await open(tester, (_) => const HowMuchDialog(rule: rule, dish: 'General Tso\'s Chicken'));
      await typedIn(tester, find.byType(TextField));
      await reached(tester, [find.widgetWithText(FilledButton, 'Manager PIN')]);
    });

    testWidgets('a tag for somebody on the staff', (tester) async {
      final t = await terminal(tester);
      const amy = StaffEntry(staffId: 's1', name: 'Amy', role: 'server');
      await open(tester, (_) => TagEnrollDialog(api: t.api, token: 'tok-admin', staff: amy, device: 't1'));
      await typedIn(tester, key('tag-typed'));
      await reached(tester, [find.widgetWithText(FilledButton, 'Save')]);
    });

    testWidgets('a new text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = large;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await texts.pumpTexts(tester, size: small, theme: PosTheme.light());
      await texts.tapKey(tester, 'text-new');
      await typedIn(tester, key('text-new-number'));
      await reached(tester, [key('text-new-name'), key('text-new-open')]);
    });

    testWidgets('a shift taken off the time clock', (tester) async {
      final h = await clock.pumpHours(tester, size: small);
      h.t.hub.shifts.add(clock.shift('a1', 's1', 'Amy', 'server', clock.ms(11), outMs: clock.ms(15, 30)));
      smallPhone(tester);
      await tester.pumpWidget(
        app(
          TimeClockScreen(
            api: h.t.api,
            token: 'tok-admin',
            device: 't1',
            now: () => clock.at(20),
            pickDay: h.pickDay,
            pickTime: h.pickTime,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await clock.tapKey(tester, 'shift:a1');
      await clock.tapKey(tester, 'shift-take-off');
      await typedIn(tester, key('take-off-reason'));
      await reached(tester, [key('take-off-save')]);
    });

    testWidgets('a new dish in the menu editor', (tester) async {
      final api = CostsHub().api();
      smallPhone(tester);
      await tester.pumpWidget(app(MenuEditorScreen(api: api, settings: api.settings, token: 'tok')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New dish'));
      await tester.pumpAndSettle();
      await typedIn(tester, find.widgetWithText(TextField, 'English name'));
      await reached(tester, [
        find.widgetWithText(TextField, 'Menu number (optional)'),
        find.text('On the menu at'),
        find.widgetWithText(FilledButton, 'Add'),
      ]);
    });
  });

  group('A box that is one line to type in is not squeezed under a long title:', () {
    testWidgets('how many of a dish', (tester) async {
      await checkOf(tester, {'L1': toGoLine("General Tso's Chicken with broccoli and extra sauce")});
      await tester.longPress(key('qty-L1'));
      await tester.pumpAndSettle();
      await wholeAndReached(tester, key('qty-field'), find.widgetWithText(FilledButton, 'Set'));
      await stop(tester);
    });

    testWidgets('what a bag is called', (tester) async {
      await checkOf(tester, {'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)});
      await tester.ensureVisible(pencil(2));
      await tester.pumpAndSettle();
      await tester.tap(pencil(2));
      await tester.pumpAndSettle();
      await wholeAndReached(tester, key('bag-name-field'), find.widgetWithText(FilledButton, 'Save'));
      await stop(tester);
    });
  });

  group('A list to pick from is as wide as its box, however long a name in it is:', () {
    testWidgets('what a discount is on, where a dish of the check has a long name', (tester) async {
      await open(
        tester,
        (_) => const DiscountSheet(
          rules: PricingRules(
            discounts: [DiscountRule(code: 'loyalty', name: 'Loyalty', approval: 'none')],
          ),
          lines: [
            CheckLine(
              lineId: 'L1',
              name: 'General Gau\'s chicken dinner combination with pork fried rice',
              qty: 2,
              total: '31.90',
            ),
          ],
        ),
      );
      await tester.tap(key('reason:loyalty'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // "The whole check" stands on one line there: cut with dots where it has to be, never down to a
      // second line that the list has no room to show
      expect(linesOf(tester, find.text('The whole check')), 1);
      final box = tester.getRect(find.byType(Dialog));
      final list = tester.getRect(key('discount-scope'));
      expect(list.left, greaterThanOrEqualTo(box.left));
      expect(list.right, lessThanOrEqualTo(box.right));
      // and with the long dish picked, its name is cut with dots: it does not push the list wider
      await tester.ensureVisible(key('discount-scope'));
      await tester.tap(key('discount-scope'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('General Gau').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(linesOf(tester, find.textContaining('General Gau').hitTestable()), 1);
      expect(tester.getRect(key('discount-scope')).right, lessThanOrEqualTo(box.right));
    });
  });

  group('The button that takes one off an option', () {
    // a tile as wide and as tall as the grid makes one on a phone
    final (columns: _, :width, :height) = ChoiceTile.grid(358);

    Future<(List<String>, Rect)> tile(WidgetTester tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: height,
                child: ChoiceTile(
                  key: const ValueKey('tile'),
                  groupLabel: 'Add',
                  name: 'Extra broccoli ×2',
                  priceLabel: '+2.00',
                  available: true,
                  selected: true,
                  onTap: () => pressed.add('one more'),
                  onRemove: () => pressed.add('one fewer'),
                ),
              ),
            ),
          ),
        ),
      );
      return (pressed, tester.getRect(key('tile')));
    }

    testWidgets('is as large as a finger needs, and reaches the corner of its tile', (tester) async {
      final (pressed, at) = await tile(tester);
      final button = tester.getRect(find.byTooltip('One fewer'));
      expect((button.width, button.height), (44, 44));
      expect(button.bottomRight, at.bottomRight); // (the tile's edge is drawn over it)
      // a finger that lands between the sign and the tile's edge takes one off: on those two strips, 11
      // wide, it used to add one more
      await tester.tapAt(at.bottomRight - const Offset(5, 24));
      await tester.tapAt(at.bottomRight - const Offset(24, 5));
      await tester.tapAt(at.bottomRight - const Offset(43, 43));
      expect(pressed, ['one fewer', 'one fewer', 'one fewer']);
      await tester.tapAt(at.centerLeft + const Offset(20, 0));
      expect(pressed.last, 'one more');
    });

    testWidgets('has its sign in its middle, as far from the tile\'s edge on both sides, and the name beside it', (
      tester,
    ) async {
      final (_, at) = await tile(tester);
      final sign = tester.getRect(find.byIcon(Icons.remove_circle_outline));
      expect(sign.size, const Size(22, 22));
      expect(sign.center, at.bottomRight - const Offset(22, 22));
      final name = tester.getRect(find.text('Extra broccoli ×2'));
      expect(name.left, at.left + 10);
      expect(name.right, lessThanOrEqualTo(sign.left - 4)); // the name ends before the sign
      expect(name.width, width - 2 * 10 - 27);
    });

    testWidgets('is not there, and takes no room, on an option that has nothing to take off', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: height,
                child: ChoiceTile(
                  key: const ValueKey('tile'),
                  groupLabel: 'Add',
                  name: 'Extra broccoli',
                  available: true,
                  selected: false,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byTooltip('One fewer'), findsNothing);
      expect(tester.getSize(find.text('Extra broccoli')).width, width - 2 * 1 - 2 * 9);
    });
  });

  test('every box that is typed in can scroll: the whole of it, or its own inside', () {
    final typedIn = RegExp(r'\b(TextField|TextFormField|PhoneBox)\(');
    // (what a FootInView holds over its foot scrolls: lib/screens/foot_in_view.dart)
    final scrolls = RegExp(r'scrollable: true|SingleChildScrollView\(|ListView|CustomScrollView\(|FootInView\(');
    // The one box whose inside gives way instead: the room under the box a dish is found in is as tall as
    // what the keyboard leaves, and what is in it scrolls there (docs/nothing-shifts.md, "Under a box").
    const givesWay = {'lib/screens/dish_finder.dart'};
    var boxes = 0;
    final stuck = <String>[];
    for (final file in sources()) {
      for (final box in inside(file.readAsStringSync(), 'AlertDialog(')) {
        if (!typedIn.hasMatch(box)) continue;
        boxes++;
        if (!scrolls.hasMatch(box) && !givesWay.contains(file.path)) stuck.add(file.path);
      }
    }
    expect(boxes, greaterThan(50)); // the scan still finds them
    expect(stuck, isEmpty);
  });

  test('every button that is only a sign has a name, which a screen reader says and a long press shows', () {
    var buttons = 0;
    final nameless = <String>[];
    for (final file in sources()) {
      for (final button in inside(file.readAsStringSync(), 'IconButton(')) {
        buttons++;
        // (the name is on the sign itself where a tooltip has no overlay to open in: the phone strip, the
        // sign-in pad, a kitchen screen)
        if (!button.contains('tooltip:') && !button.contains('semanticLabel:')) nameless.add(file.path);
      }
    }
    expect(buttons, greaterThan(140)); // the scan still finds them
    expect(nameless, isEmpty);
  });
}
