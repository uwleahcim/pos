import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/print_sizes.dart';
import 'package:pos_app/screens/paper_view.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/text_size_picker.dart';
import 'package:pos_app/screens/theme.dart';

import 'hub.dart';
import 'text_size.dart';

/// The sizes of a line of a paper: the scale of ten, Tall and Wide, the slider that picks them in the layout
/// editor, and the paper as a screen draws it (docs/print-sizes.md).

final _light = PosTheme.light(); // one for every pump: a new theme is itself an animation
final _dark = PosTheme.dark();

Finder key(String name) => find.byKey(ValueKey(name));

const tablet = Size(1180, 820);
const phone = Size(390, 844);
const smallPhone = Size(320, 640);

const dishes = 'field:dishes';
const table = 'field:table_name';

/// The six words a layout could say before the scale grew.
const before = ['small', 'normal', 'medium', 'tall', 'large', 'xlarge'];

Future<Terminal> showLayouts(
  WidgetTester tester, {
  Size size = tablet,
  bool dark = false,
  double scale = 1,
  void Function(Hub hub)? arrange,
}) async {
  final t = await terminal(tester);
  arrange?.call(t.hub);
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? _dark : _light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: PrintLayoutsScreen(api: t.api, token: 'tok-admin', initialDocType: 'ticket'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Brings a row of the editor onto the screen (the list lays out only the rows near what shows).
Future<void> reach(WidgetTester tester, Finder it, {double alignment = 0.3}) async {
  final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  if (it.evaluate().isEmpty) {
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }
  while (it.evaluate().isEmpty && position.pixels < position.maxScrollExtent) {
    position.jumpTo(math.min(position.pixels + 200, position.maxScrollExtent));
    await tester.pump();
  }
  await Scrollable.ensureVisible(tester.element(it.first), alignment: alignment);
  await tester.pumpAndSettle();
}

/// Opens a field's settings and brings its size slider onto the screen.
Future<void> open(WidgetTester tester, String id) async {
  await reach(tester, key('element:$id'));
  await tester.tap(find.descendant(of: key('element:$id'), matching: find.byType(InkWell)).first);
  await tester.pumpAndSettle();
  await reach(tester, key('size-slider:$id'));
}

String says(WidgetTester tester, String id, {String what = 'size'}) => tester.widget<Text>(key('$what-says:$id')).data!;

LayoutElement kept(Terminal t, String id, {String profile = 'ticket-default'}) {
  final profiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
  return LayoutProfile.fromJson(profiles.firstWhere((p) => p['id'] == profile)).findElement(id)!;
}

/// The fake hub's layouts with the size of one field of the kitchen ticket said.
void sized(Hub hub, String field, String size, {String? modSize}) {
  final layouts = hub.printLayouts!;
  hub.printLayouts = {
    ...layouts,
    'profiles': [
      for (final profile in (layouts['profiles'] as List).cast<Map<String, dynamic>>())
        {
          ...profile,
          'elements': [
            for (final el in (profile['elements'] as List).cast<Map<String, dynamic>>())
              if (el['field'] == field)
                {
                  ...el,
                  'size': size,
                  if (modSize != null) 'options': {...(el['options'] as Map? ?? const {}), 'mod_size': modSize},
                }
              else
                el,
          ],
        },
    ],
  };
}

Widget paper(List<PaperStep> steps, {double width = 340}) => MaterialApp(
  theme: _light,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: PaperView(pages: [steps], width: width),
    ),
  ),
);

PaperStep line(String text, {String? size, bool big = false, String? align, bool invert = false}) =>
    PaperStep(kind: 'line', text: text, size: size, big: big, align: align, invert: invert);

void main() {
  group('a size is one word', () {
    test('the scale is ten steps, and the five there were are among them', () {
      expect(textSteps.map((step) => step.name), [
        'small', 'normal', 'size3', 'medium', 'size5', 'large', 'size7', 'xlarge', 'size9', 'size10', //
      ]);
      final scales = [for (final step in textSteps) step.scale];
      expect(scales, [...scales]..sort(), reason: 'each one bigger');
      expect(scales.toSet().length, scales.length);
      // What a screen drew the five at, it draws them at.
      expect(
        {
          for (final name in ['small', 'normal', 'medium', 'large', 'xlarge']) name: TextSize.parse(name)!.step.scale,
        },
        {'small': 0.75, 'normal': 1.0, 'medium': 1.4, 'large': 2.0, 'xlarge': 2.8},
      );
    });

    test('the six words there were mean what they meant, and are said as they were', () {
      for (final word in before) {
        expect(TextSize.parse(word)!.word, word);
      }
      expect(TextSize.parse('tall'), const TextSize(tall: true));
      expect(
        [for (final word in before) textSizeLabel(word)],
        [for (final word in before) textSizeLabels[word]],
        reason: 'a row of the editor says them as it did',
      );
    });

    test('a step and what stretches it are one word, however they were said', () {
      expect(TextSize.parse('normal-tall')!.word, 'tall');
      expect(TextSize.parse('wide-tall')!.word, 'tall-wide');
      expect(TextSize.parse('large-wide-tall')!.word, 'large-tall-wide');
      expect(const TextSize(place: 6, wide: true).word, 'size7-wide');
      final every = {
        for (var place = 0; place < textSteps.length; place++)
          for (final tall in [false, true])
            for (final wide in [false, true]) TextSize(place: place, tall: tall, wide: wide).word,
      };
      expect(every.length, 40);
      for (final word in every) {
        expect(TextSize.parse(word)!.word, word);
      }
    });

    test('the editor says a size in words', () {
      expect(textSizeLabel('large'), 'Large');
      expect(textSizeLabel('size7'), 'Size 7');
      expect(textSizeLabel('large-tall'), 'Large · Tall');
      expect(textSizeLabel('size7-tall-wide'), 'Size 7 · Tall · Wide');
      expect(textSizeLabel('wide'), 'Wide');
      expect(textSizeLabel('tall-wide'), 'Tall · Wide');
      expect(textSizeLabel('enormous'), 'enormous', reason: 'a word that is no size is said as it is');
    });

    test('what is no size is none, and a line that says one is large where it says big', () {
      for (final word in ['', 'huge', 'size11', 'tall-tall', 'large-', '-', 'Large', 'large-large']) {
        expect(TextSize.parse(word), isNull, reason: word);
      }
      expect(TextSize.parse(null), isNull);
      expect(line('x', size: 'huge').effectiveSize, 'normal');
      expect(line('x', size: 'huge', big: true).effectiveSize, 'large');
      expect(line('x', big: true).effectiveSize, 'large');
      expect(line('x', size: 'size7-wide', big: true).effectiveSize, 'size7-wide');
      expect(line('x', size: 'normal-tall').effectiveSize, 'tall');
    });

    test('the hub says which steps it prints, and the slider stops at those', () {
      final all = LayoutCatalog.fromJson({
        'text_scale': [for (final step in textSteps) step.name],
        'text_stretches': ['tall', 'wide'],
      });
      expect(all.textPlaces, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(all.hasTextScale, isTrue);
      final some = LayoutCatalog.fromJson({
        'text_scale': ['xlarge', 'size12', 'normal', 'small'],
      });
      expect(some.textPlaces, [0, 1, 7], reason: 'in this app\'s order, without a step it does not know');
      expect(some.textStretches, isEmpty);
      final older = LayoutCatalog.fromJson({'text_sizes': before});
      expect(older.hasTextScale, isFalse, reason: 'a hub from before the scale');
    });
  });

  group('the paper on a screen', () {
    double high(WidgetTester tester, String words) => tester.getSize(find.text(words)).height;

    testWidgets('draws each step bigger than the one before', (tester) async {
      await tester.pumpWidget(paper([for (final step in textSteps) line(step.name, size: step.name)]));
      final heights = [for (final step in textSteps) high(tester, step.name)];
      expect(heights, [...heights]..sort());
      expect(heights.toSet().length, heights.length);
    });

    testWidgets('a tall line takes the room it is drawn in: what is under it starts under it', (tester) async {
      await tester.pumpWidget(paper([line('plain'), line('made tall', size: 'tall'), line('under')]));
      final plain = tester.getRect(find.text('plain'));
      final stretch = tester.getRect(find.byType(PaperStretch));
      expect(stretch.height, closeTo(plain.height * tallDrawn, 0.01));
      expect(stretch.width, closeTo(plain.width, 0.01), reason: 'no wider than the paper');
      expect(tester.getRect(find.text('under')).top, greaterThanOrEqualTo(stretch.bottom - 0.01));
      expect(stretch.top, greaterThanOrEqualTo(plain.bottom - 0.01));
      // And it is drawn that much higher, from its top.
      final drawn = tester.getRect(find.text('made tall'));
      expect(drawn.top, closeTo(stretch.top, 0.01));
      expect(drawn.height, closeTo(stretch.height, 0.01));
    });

    testWidgets('a wide line is laid out on half the paper and drawn across all of it', (tester) async {
      const words = 'General Gao\'s Chicken with extra broccoli';
      await tester.pumpWidget(paper([line(words), line(words, size: 'wide'), line('under')]));
      final plain = tester.getRect(find.text(words).first);
      final stretch = tester.getRect(find.byType(PaperStretch));
      expect(stretch.width, closeTo(plain.width, 0.01), reason: 'as wide as the paper');
      // Half as many of its letters fit a line, so it goes on below, and what is under it starts under it.
      expect(stretch.height, greaterThan(plain.height));
      expect(tester.getRect(find.text('under')).top, greaterThanOrEqualTo(stretch.bottom - 0.01));
      final inner = tester.renderObject<RenderBox>(find.text(words).last);
      expect(inner.size.width, closeTo(plain.width / 2, 0.01), reason: 'laid out on half the paper');
    });

    testWidgets('a wide line that is centred or at the right stays there', (tester) async {
      await tester.pumpWidget(
        paper([line('12', size: 'large-wide', align: 'center'), line('34', size: 'large-wide', align: 'right')]),
      );
      final sheet = tester.getRect(find.byType(PaperStretch).first);
      final centred = tester.getRect(find.text('12'));
      expect(centred.left, closeTo(sheet.left, 0.01));
      expect(
        centred.right,
        closeTo(sheet.right, 0.01),
        reason: 'the line is the paper\'s width, its words in its middle',
      );
      final right = tester.getRect(find.text('34'));
      expect(right.right, closeTo(sheet.right, 0.01));
    });

    testWidgets('a bar of white on black is black across the paper when wide', (tester) async {
      await tester.pumpWidget(paper([line('plain'), line('VOID', size: 'wide', invert: true)]));
      final bar = tester.getRect(find.ancestor(of: find.text('VOID'), matching: find.byType(Container)).first);
      expect(bar.width, closeTo(tester.getRect(find.text('plain')).width, 0.01));
    });

    testWidgets('two columns keep the right one at the paper\'s edge when wide and tall', (tester) async {
      await tester.pumpWidget(
        paper([
          const PaperStep(kind: 'cols', text: 'Due', right: '\$6.22'),
          const PaperStep(kind: 'cols', text: 'Due', right: '\$6.22', size: 'large-tall-wide', big: true),
          line('under'),
        ]),
      );
      final plain = tester.getRect(find.text('\$6.22').first);
      final wide = tester.getRect(find.text('\$6.22').last);
      expect(wide.right, closeTo(plain.right, 0.01));
      final stretch = tester.getRect(find.byType(PaperStretch));
      expect(tester.getRect(find.text('under')).top, greaterThanOrEqualTo(stretch.bottom - 0.01));
    });

    testWidgets('a word of a newer hub is drawn large where the step says big, and normal otherwise', (tester) async {
      await tester.pumpWidget(
        paper([
          line('normal'),
          line('large', big: true),
          line('new and big', size: 'size14', big: true),
          line('new', size: 'size14'),
        ]),
      );
      expect(high(tester, 'new and big'), high(tester, 'large'));
      expect(high(tester, 'new'), high(tester, 'normal'));
    });

    testWidgets('the editor\'s own sample says the size it was asked for', (tester) async {
      final settings = PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts());
      final profile = settings.profiles.firstWhere((p) => p.id == 'ticket-default');
      final sized = profile.copyWith(
        elements: [
          for (final el in profile.elements)
            el.field == 'dishes' ? el.copyWith(size: 'size7-wide', options: {...el.options, 'mod_size': 'tall'}) : el,
        ],
      );
      final steps = buildInstantPreview(sized, const []).expand((page) => page).toList();
      final dish = steps.firstWhere((step) => step.text.contains('Kung Pao'));
      expect(dish.size, 'size7-wide');
      expect(dish.textSize, const TextSize(place: 6, wide: true));
      expect(steps.where((step) => step.size == 'tall'), isNotEmpty, reason: 'the choices under a dish');
    });
  });

  group('the size slider of the layout editor', () {
    testWidgets('stops at the ten steps, numbered under it, and names the one picked', (tester) async {
      await showLayouts(tester);
      await open(tester, dishes);
      final slider = tester.widget<Slider>(key('size-slider:$dishes'));
      expect(slider.divisions, 9);
      expect(slider.value, 5, reason: 'dishes are large on a kitchen ticket');
      expect(says(tester, dishes), 'Large');
      // Each number stands under its stop.
      final track = tester.getRect(key('size-slider:$dishes'));
      for (var stop = 1; stop <= 10; stop++) {
        final mark = tester.getRect(key('size-mark:$dishes:$stop'));
        expect(mark.center.dx, closeTo(track.left + 16 + (track.width - 32) * (stop - 1) / 9, 0.5), reason: '$stop');
        expect(mark.top, greaterThanOrEqualTo(track.bottom - 0.5));
      }
      expect(tester.widget<Text>(key('size-mark:$dishes:10')).data, '10');
    });

    testWidgets('a tap on a stop picks that step, and the paper and the row say it', (tester) async {
      await showLayouts(tester);
      await open(tester, dishes);
      await pickSize(tester, 'size-slider:$dishes', 'size7');
      expect(tester.widget<Slider>(key('size-slider:$dishes')).value, 6);
      expect(says(tester, dishes), 'Size 7');
      // (twice: at the slider, and on the row's own line)
      expect(find.descendant(of: key('element:$dishes'), matching: find.text('Size 7')), findsNWidgets(2));
      final paper = tester.widget<PaperView>(find.byType(PaperView));
      final dish = paper.pages.expand((page) => page).firstWhere((step) => step.text.contains('Kung Pao'));
      expect(dish.size, 'size7');

      await pickSize(tester, 'size-slider:$dishes', 'small');
      expect(says(tester, dishes), 'Small');
      await pickSize(tester, 'size-slider:$dishes', 'size10');
      expect(says(tester, dishes), 'Size 10');
    });

    testWidgets('a drag along it goes from stop to stop', (tester) async {
      await showLayouts(tester);
      await open(tester, dishes);
      final track = tester.getRect(key('size-slider:$dishes'));
      final step = (track.width - 32) / 9;
      final finger = await tester.startGesture(Offset(track.left + 16 + step * 5, track.center.dy));
      await tester.pump();
      final seen = <String>[];
      for (var n = 0; n < 8; n++) {
        await finger.moveBy(Offset(step / 2, 0));
        await tester.pump();
        seen.add(says(tester, dishes));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(seen.toSet(), containsAll(['Size 7', 'Extra large', 'Size 9']));
      expect(says(tester, dishes), 'Size 10');
    });

    testWidgets('Tall and Wide stretch whichever step is picked, and are highlighted without a tick', (tester) async {
      await showLayouts(tester);
      await open(tester, dishes);
      FilterChip chip(String name) => tester.widget<FilterChip>(key('size-$name:$dishes'));
      expect(chip('tall').selected, isFalse);
      expect(chip('wide').selected, isFalse);

      await tester.tap(key('size-tall:$dishes'));
      await tester.pumpAndSettle();
      expect(chip('tall').selected, isTrue);
      expect(says(tester, dishes), 'Large', reason: 'the step is the one it was');
      expect(find.descendant(of: key('element:$dishes'), matching: find.text('Large · Tall')), findsOneWidget);

      await tester.tap(key('size-wide:$dishes'));
      await tester.pumpAndSettle();
      await pickSize(tester, 'size-slider:$dishes', 'size5');
      expect(chip('tall').selected && chip('wide').selected, isTrue, reason: 'another step keeps them');
      expect(find.descendant(of: key('element:$dishes'), matching: find.text('Size 5 · Tall · Wide')), findsOneWidget);

      await tester.tap(key('size-tall:$dishes'));
      await tester.pumpAndSettle();
      expect(chip('tall').selected, isFalse);
      expect(find.descendant(of: key('element:$dishes'), matching: find.text('Size 5 · Wide')), findsOneWidget);

      // The app's own chips: highlighted, no tick (the theme's), nothing of their own.
      for (final name in ['tall', 'wide']) {
        expect(chip(name).showCheckmark, isNull);
        expect(chip(name).avatar, isNull);
        expect(chip(name).selectedColor, isNull);
      }
      expect(ChipTheme.of(tester.element(key('size-wide:$dishes'))).showCheckmark, isFalse);
    });

    testWidgets('what is picked is saved as one word', (tester) async {
      final t = await showLayouts(tester);
      await open(tester, dishes);
      await pickSize(tester, 'size-slider:$dishes', 'size7');
      await tester.tap(key('size-wide:$dishes'));
      await tester.pumpAndSettle();
      await reach(tester, key('mod-size-slider:$dishes'));
      await pickSize(tester, 'mod-size-slider:$dishes', 'normal');
      await tester.tap(key('mod-size-tall:$dishes'));
      await tester.pumpAndSettle();
      expect(says(tester, dishes, what: 'mod-size'), 'Normal');
      await tester.tap(key('layouts-save'));
      await tester.pumpAndSettle();
      expect(kept(t, dishes).size, 'size7-wide');
      expect(kept(t, dishes).options['mod_size'], 'tall', reason: 'the word a tall line always had');
    });

    testWidgets('a layout saved with Tall opens with a normal letter made tall', (tester) async {
      final t = await showLayouts(tester, arrange: (hub) => sized(hub, 'dishes', 'tall', modSize: 'xlarge'));
      await open(tester, dishes);
      expect(tester.widget<Slider>(key('size-slider:$dishes')).value, 1);
      expect(says(tester, dishes), 'Normal');
      expect(tester.widget<FilterChip>(key('size-tall:$dishes')).selected, isTrue);
      expect(tester.widget<FilterChip>(key('size-wide:$dishes')).selected, isFalse);
      expect(find.descendant(of: key('element:$dishes'), matching: find.text('Tall')), findsWidgets);
      expect(tester.widget<Slider>(key('mod-size-slider:$dishes')).value, 7);
      // Untouched, it is saved with the word it had.
      await reach(tester, key('toggle:field:server'));
      await tester.tap(key('toggle:field:server'));
      await tester.pumpAndSettle();
      await tester.tap(key('layouts-save'));
      await tester.pumpAndSettle();
      expect(kept(t, dishes).size, 'tall');
      expect(kept(t, dishes).options['mod_size'], 'xlarge');
    });

    testWidgets('nothing under the slider moves as a size is picked', (tester) async {
      await showLayouts(tester, size: phone);
      await open(tester, dishes);
      final watched = [
        key('size-slider:$dishes'),
        key('size-mark:$dishes:10'),
        key('size-tall:$dishes'),
        key('size-wide:$dishes'),
        key('align:$dishes:left'),
        key('bold:$dishes'),
      ];
      List<Rect> places() => [for (final one in watched) tester.getRect(one)];
      final was = places();
      for (final step in ['small', 'xlarge', 'size10', 'size3']) {
        await pickSize(tester, 'size-slider:$dishes', step);
        expect(places(), was, reason: step);
      }
      for (final name in ['tall', 'wide', 'tall']) {
        await tester.tap(key('size-$name:$dishes'));
        await tester.pumpAndSettle();
        expect(places(), was, reason: 'after $name');
      }
    });

    for (final dark in [false, true]) {
      testWidgets('fits a small phone with large type${dark ? ' in the dark' : ''}', (tester) async {
        await showLayouts(tester, size: smallPhone, scale: 1.5, dark: dark);
        await open(tester, dishes);
        await pickSize(tester, 'size-slider:$dishes', 'xlarge');
        await tester.tap(key('size-tall:$dishes'));
        await tester.pumpAndSettle();
        await tester.tap(key('size-wide:$dishes'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final editor = tester.getRect(key('element:$dishes'));
        for (final one in [key('size-says:$dishes'), key('size-slider:$dishes'), key('size-wide:$dishes')]) {
          final box = tester.getRect(one);
          expect(box.left, greaterThanOrEqualTo(editor.left), reason: '$one');
          expect(box.right, lessThanOrEqualTo(editor.right), reason: '$one');
        }
        // The heading is one line whatever is picked, so the slider is not pushed down under the finger.
        await reach(tester, key('mod-size-slider:$dishes'));
        final slider = tester.getRect(key('mod-size-slider:$dishes'));
        await pickSize(tester, 'mod-size-slider:$dishes', 'xlarge');
        expect(says(tester, dishes, what: 'mod-size'), 'Extra large');
        expect(tester.getRect(key('mod-size-slider:$dishes')), slider);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a hub from before the scale gets the six sizes it takes, as buttons', (tester) async {
      final t = await showLayouts(tester, arrange: (hub) => hub.textScale = false);
      await reach(tester, key('element:$dishes'));
      await tester.tap(find.descendant(of: key('element:$dishes'), matching: find.byType(InkWell)).first);
      await tester.pumpAndSettle();
      await reach(tester, key('size:$dishes:medium'));
      expect(key('size-slider:$dishes'), findsNothing);
      expect(key('size-tall:$dishes'), findsNothing);
      for (final word in before) {
        expect(key('size:$dishes:$word'), findsOneWidget);
        expect(key('mod-size:$dishes:$word'), findsOneWidget);
      }
      await tester.tap(key('size:$dishes:medium'));
      await tester.pumpAndSettle();
      await tester.tap(key('layouts-save'));
      await tester.pumpAndSettle();
      expect(kept(t, dishes).size, 'medium');
    });

    testWidgets('a field inside a row of columns has the slider and the two buttons too', (tester) async {
      await showLayouts(tester);
      await open(tester, table);
      expect(tester.widget<Slider>(key('size-slider:$table')).value, 1);
      await tester.tap(key('size-wide:$table'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('element:$table'), matching: find.text('Wide · Bold')), findsOneWidget);
    });
  });

  group('the picker by itself', () {
    Widget host(String size, List<int> places, {bool tall = true, bool wide = true, ValueChanged<String>? to}) =>
        MaterialApp(
          theme: _light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TextSizePicker(
                id: 'x',
                size: size,
                places: places,
                tall: tall,
                wide: wide,
                onChanged: to ?? (_) {},
              ),
            ),
          ),
        );

    testWidgets('stops only at the steps the hub prints, and stands at the nearest one below', (tester) async {
      final picked = <String>[];
      await tester.pumpWidget(host('size7-tall', [0, 1, 5, 7], to: picked.add));
      final slider = tester.widget<Slider>(key('size-slider:x'));
      expect(slider.divisions, 3);
      expect(slider.value, 2, reason: 'size 7 is not printed there: large is the nearest below');
      expect(tester.widget<Text>(key('size-says:x')).data, 'Large');
      expect(key('size-mark:x:6'), findsOneWidget);
      expect(key('size-mark:x:7'), findsNothing);
      slider.onChanged!(3);
      expect(picked, ['xlarge-tall'], reason: 'the stretch it had goes with it');
    });

    testWidgets('has no button for a stretch the hub does not do', (tester) async {
      await tester.pumpWidget(host('large', [0, 1, 5], wide: false));
      expect(key('size-tall:x'), findsOneWidget);
      expect(key('size-wide:x'), findsNothing);
      await tester.pumpWidget(host('large', [0, 1, 5], tall: false, wide: false));
      expect(key('size-tall:x'), findsNothing);
    });

    testWidgets('a word that is no size is said as it is, and the slider stands at normal', (tester) async {
      final picked = <String>[];
      await tester.pumpWidget(host('size14-tall', [0, 1, 5, 7], to: picked.add));
      expect(tester.widget<Text>(key('size-says:x')).data, 'size14-tall');
      expect(tester.widget<Slider>(key('size-slider:x')).value, 1);
      await tester.tap(key('size-wide:x'));
      expect(picked, ['wide']);
    });

    testWidgets('a screen reader hears the step by its name', (tester) async {
      await tester.pumpWidget(host('large', [for (var place = 0; place < textSteps.length; place++) place]));
      final slider = tester.widget<Slider>(key('size-slider:x'));
      expect(slider.semanticFormatterCallback!(7), 'Extra large');
      expect(slider.label, 'Large');
    });
  });
}
