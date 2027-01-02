import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/clock.dart';
import 'package:pos_app/floor.dart';
import 'package:pos_app/screens/booking_dialog.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show contrast;
import 'look_leftovers_test.dart' show whole;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'texts_test.dart' show key;

/// The two boxes a reservation is filled in with: the time it is for and the table it holds
/// (docs/reservations.md). Their buttons are read at a glance by a host with a phone at the ear.

const phone = Size(390, 844), small = Size(320, 568);

Future<void> pumpBox(WidgetTester tester, Widget box, {Size size = phone, double type = 1, bool dark = false}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(theme: dark ? PosTheme.dark() : PosTheme.light(), home: box));
  await tester.pumpAndSettle();
}

TableSpot table(String id, {int seats = 4}) =>
    TableSpot(id: id, label: id, room: 'main', x: 0, y: 0, w: 1, h: 1, seats: seats);

Finder wordsOf(String button) => find.descendant(of: key(button), matching: find.byType(RichText));

/// What a button says, a line of words at a time.
List<String> said(WidgetTester tester, String button) => [
  for (final words in tester.widgetList<RichText>(wordsOf(button))) words.text.toPlainText(),
];

/// How much smaller than they are laid out the words of [button] are painted: 1 is their full size.
double painted(WidgetTester tester, String button) => [
  for (final words in wordsOf(button).evaluate()) (words.renderObject! as RenderBox).getTransformTo(null).entry(0, 0),
].reduce((a, b) => a < b ? a : b);

/// The worst contrast of the words on [button] with what the button is filled with.
double read(WidgetTester tester, String button) {
  final style = tester.widget<ButtonStyleButton>(key(button));
  final under = Theme.of(tester.element(key(button))).colorScheme.surfaceContainerHigh;
  final paper = tester.widget<Material>(find.descendant(of: key(button), matching: find.byType(Material)).first);
  final fades = [
    for (final faded in tester.widgetList<Opacity>(find.ancestor(of: key(button), matching: find.byType(Opacity))))
      faded.opacity,
  ].fold(1.0, (a, b) => a * b);
  Color seen(Color color, Color on) => Color.alphaBlend(color.withValues(alpha: color.a * fades), on);
  final ground = seen(paper.color!, under);
  expect(style.enabled, isTrue);
  return [
    for (final words in tester.widgetList<RichText>(wordsOf(button)))
      contrast(seen(words.text.style!.color!, ground), ground),
  ].reduce((a, b) => a < b ? a : b);
}

void main() {
  setUpAll(deviceLetters);

  group('the time of a reservation', () {
    testWidgets('an hour says morning or evening on its first button, and the quarters after it are short', (
      tester,
    ) async {
      await pumpBox(tester, const TimeGrid(picked: '18:30'));
      expect(said(tester, 'time:18:00'), ['6:00 PM']);
      expect(said(tester, 'time:18:15'), ['6:15']);
      expect(said(tester, 'time:18:30'), ['6:30']);
      // whoever has the screen read out hears the whole of it
      expect(tester.getSemantics(key('time:18:15')).label, '6:15 PM');
    });

    testWidgets('to 24 hours every button is as it was', (tester) async {
      final was = hoursTo24;
      hoursTo24 = () => true;
      addTearDown(() => hoursTo24 = was);
      await pumpBox(tester, const TimeGrid(picked: '18:30'));
      expect(said(tester, 'time:18:00') + said(tester, 'time:18:15'), ['18:00', '18:15']);
    });

    for (final (name, size, type) in [('a phone', phone, 1.0), ('a small phone with large type', small, 1.3)]) {
      testWidgets('on $name the quarters are written in one size, none of them made small to fit', (tester) async {
        await pumpBox(
          tester,
          const TimeGrid(picked: '21:30'),
          size: size,
          type: type,
        );
        for (final time in ['21:15', '21:30', '22:15', '22:45']) {
          expect(painted(tester, 'time:$time'), 1, reason: time);
        }
      });
    }

    testWidgets('on a phone the hours are written in one size too', (tester) async {
      await pumpBox(tester, const TimeGrid(picked: '21:30'));
      expect(
        [
          for (final hour in [21, 22, 23]) painted(tester, 'time:$hour:00'),
        ],
        [1, 1, 1],
      );
    });
  });

  group('the table a reservation holds', () {
    final tables = [table('A7'), table('A8'), table('B1', seats: 2), table('B5')];
    const held = {'A7': (clock: '7:15 PM', name: 'Garcia'), 'B5': (clock: '7:15 PM', name: 'Konstantinopolous')};

    for (final dark in [false, true]) {
      testWidgets('is read on every button, ${dark ? 'dark' : 'light'}: the one picked that another holds too, and '
          'one with too few seats', (tester) async {
        await pumpBox(
          tester,
          TablePicker(tables: tables, picked: 'A7', guests: 4, held: held),
          dark: dark,
        );
        expect(
          {
            for (final id in ['A7', 'A8', 'B1', 'B5']) id: read(tester, 'table:$id'),
          },
          {
            for (final id in ['A7', 'A8', 'B1', 'B5']) id: greaterThanOrEqualTo(4.5),
          },
        );
      });
    }

    testWidgets('says who else holds it at its full size, and the time alone where the name is too long', (
      tester,
    ) async {
      await pumpBox(tester, TablePicker(tables: tables, picked: 'A8', guests: 4, held: held));
      expect(said(tester, 'table:A7'), ['A7', '7:15 Garcia']);
      expect(said(tester, 'table:B5'), ['B5', '7:15 PM']);
      for (final id in ['A7', 'A8', 'B5']) {
        expect(painted(tester, 'table:$id'), 1, reason: id);
        for (final words in wordsOf('table:$id').evaluate()) {
          expect(whole(words.renderObject! as RenderParagraph), isTrue, reason: id);
        }
      }
    });
  });
}
