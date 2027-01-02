import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/comes_over.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/paper_feed.dart';
import 'package:pos_app/screens/paper_view.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'all_set.dart' show boxedHead, rowsOfTheTicket;
import 'hub.dart';

/// How the print layout editor looks and moves (docs/print-layouts-look.md): the paper in its tray under a
/// printer's slot, when it comes out of the slot and when it does not, a row's settings unfolding under its
/// line, the one roundness of its rows, and a phone's paper over its editor. What the editor does to a
/// layout is in print_layouts_test.dart; nothing here is about what is printed.

final _light = PosTheme.light(); // (one for every pump: a new theme is itself an animation)
final _dark = PosTheme.dark();

Finder key(String name) => find.byKey(ValueKey(name));

const smallPhone = Size(360, 640);
const phone = Size(390, 844);
const tablet = Size(1180, 820);

const dishes = 'field:dishes';

/// The editor on a screen of [size], in the app's own theme: a look is tested in the theme the devices have.
/// With [settle] false it is left as the hub's answer arrives, at the frame its paper is first on the screen.
Future<Terminal> showLayouts(
  WidgetTester tester, {
  Size size = tablet,
  bool dark = false,
  double scale = 1,
  bool still = false,
  bool settle = true,
  String? family,
  void Function(Hub hub)? fill,
}) async {
  final t = await terminal(tester);
  fill?.call(t.hub);
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? _dark : _light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: still),
        child: child!,
      ),
      home: PrintLayoutsScreen(api: t.api, token: 'tok-admin', initialDocType: family),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var n = 0; n < 6 && fedPapers(tester).isEmpty; n++) {
      await tester.pump();
    }
  }
  return t;
}

Set<RenderPaperFed> fedPapers(WidgetTester tester) => tester.allRenderObjects.whereType<RenderPaperFed>().toSet();

/// How far above its place the paper is drawn now.
double raised(WidgetTester tester) => fedPapers(tester).single.raised;

/// What scrolls the editor's rows.
ScrollableState editorScroll(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first);

/// Whether nothing on the screen is [it] (the first of nothing is nothing, too).
bool missing(Finder it) {
  try {
    return it.evaluate().isEmpty;
  } on StateError {
    return true;
  }
}

/// Brings a row of the editor onto the screen: the list lays out only the rows near what shows.
Future<void> reach(WidgetTester tester, Finder it) async {
  final position = editorScroll(tester).position;
  if (missing(it)) {
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }
  while (missing(it) && position.pixels < position.maxScrollExtent) {
    position.jumpTo(math.min(position.pixels + 200, position.maxScrollExtent));
    await tester.pump();
  }
  await tester.ensureVisible(it);
  await tester.pumpAndSettle();
}

/// The line of a row of the editor (its card's head), which a tap opens.
Finder head(String id) => find.descendant(of: key('element:$id'), matching: find.byType(InkWell)).first;

Card card(WidgetTester tester, String id) => tester.widget<Card>(key('element:$id'));

double radiusOf(Card card) => ((card.shape! as RoundedRectangleBorder).borderRadius as BorderRadius).topLeft.x;

void main() {
  group('the paper', () {
    testWidgets('lies in a tray darker than the screen, from edge to edge of its pane, by day and in the dark', (
      tester,
    ) async {
      for (final dark in [false, true]) {
        await showLayouts(tester, dark: dark);
        final scheme = Theme.of(tester.element(key('layout-paper-stage'))).colorScheme;
        final tray = tester.widget<Container>(key('layout-paper-stage')).decoration! as BoxDecoration;
        expect(tray.color, scheme.surfaceContainerHigh);
        expect(tray.borderRadius, const BorderRadius.vertical(top: Radius.circular(20)));
        expect(
          PaperView.paper.computeLuminance(),
          greaterThan(tray.color!.computeLuminance()),
          reason: 'the paper is the brightest thing in its tray',
        );

        final box = tester.getRect(key('layout-paper-stage'));
        expect(box.width, 390, reason: 'the pane beside the editor');
        expect(box.right, tablet.width);
        final paper = tester.getRect(key('layout-live-paper'));
        expect(paper.left, greaterThan(box.left));
        expect(paper.right, lessThan(box.right));
        expect(find.byKey(const ValueKey('paper-slot')), findsOneWidget);
      }
    });

    testWidgets('is as wide as it was before it had a tray, on a phone too', (tester) async {
      // (an 80 mm paper is drawn 340 wide where there is room, and as wide as the screen leaves it where not)
      await showLayouts(tester);
      expect(tester.getSize(key('layout-live-paper')).width, 340);

      for (final (size, wide) in [(phone, 340.0), (smallPhone, 328.0)]) {
        await tester.pumpWidget(const SizedBox());
        await showLayouts(tester, size: size);
        await tester.tap(find.text('Preview'));
        await tester.pumpAndSettle();
        expect(tester.getSize(key('layout-live-paper')).width, wide, reason: '$size');
        // the tray reaches both edges of the phone, and the slot is inside it
        final tray = tester.getRect(key('layout-paper-stage'));
        expect((tray.left, tray.right), (0, size.width));
        final slot = tester.getRect(key('paper-slot'));
        expect(slot.left, greaterThanOrEqualTo(0));
        expect(slot.right, lessThanOrEqualTo(size.width));
        expect(slot.width, wide + 2 * PaperFeed.past);
      }
    });

    testWidgets('comes out of the slot once as the screen opens, and then stands', (tester) async {
      await showLayouts(tester, settle: false);
      final box = tester.getRect(key('layout-live-paper'));
      expect(raised(tester), PaperFeed.travel);

      await tester.pump(const Duration(milliseconds: 120));
      expect(raised(tester), inExclusiveRange(0, PaperFeed.travel));
      expect(tester.getRect(key('layout-live-paper')).topLeft, box.topLeft, reason: 'drawn coming, not laid out so');

      // the hub's own drawing of the paper comes a moment later: it is the same paper, which does not start again
      var last = raised(tester);
      for (var frame = 0; frame < 30 && last > 0; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(raised(tester), lessThanOrEqualTo(last));
        last = raised(tester);
      }
      expect(last, 0);
      await tester.pumpAndSettle();
      expect(raised(tester), 0);
    });

    testWidgets('comes out again when another paper is asked for', (tester) async {
      await showLayouts(tester);
      expect(raised(tester), 0);

      Future<void> asksFor(String what, Finder button) async {
        await reach(tester, button);
        expect(raised(tester), 0, reason: 'before $what');
        await tester.tap(button);
        await tester.pump();
        expect(raised(tester), greaterThan(0), reason: what);
        await tester.pumpAndSettle();
        expect(raised(tester), 0, reason: 'after $what');
      }

      await asksFor('another sample order', key('scenario:takeout'));
      await asksFor('another width of paper', key('paper-width:58mm'));
      await asksFor('another kind of paper', key('family:bill'));
      await asksFor('the paid receipt', key('scenario:paid'));
      await asksFor('another kind again', key('family:ticket'));
      final other = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('profile:') && key.value != 'profile:ticket-default';
      });
      await asksFor('another layout of the same kind', other.first);
    });

    testWidgets('does not come out again for a change to the layout it shows', (tester) async {
      await showLayouts(tester);

      Future<void> stands(String what, Finder button) async {
        await reach(tester, button);
        await tester.tap(button);
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(raised(tester), 0, reason: '$what, frame $frame');
        }
        await tester.pumpAndSettle();
        expect(raised(tester), 0, reason: what);
      }

      await stands('a field switched off', key('toggle:field:server'));
      await stands('a row moved down', key('down:field:station_header'));
      await stands('a row opened', head(dishes));
      await stands('its size changed', key('size-tall:$dishes'));
      await stands('its words put in the middle', key('align:$dishes:center'));
    });

    testWidgets('stands from the start on a device set to reduce motion, another one too', (tester) async {
      await showLayouts(tester, still: true, settle: false);
      expect(raised(tester), 0);
      await tester.pumpAndSettle();
      await tester.tap(key('family:bill'));
      await tester.pump();
      expect(raised(tester), 0);
      await tester.pumpAndSettle();
    });
  });

  group('a row of the editor', () {
    // There is nothing above the first row to move it over, so its arrow up is gray, and the tap went on to the row
    // behind it: its settings unfolded under the finger (until 2026-12-29).
    // The first row of a layout cannot go further up.
    const columns = 'grid:ticket_meta';
    bool isColumns(Map<String, dynamic> row) => row['id'] == columns;
    for (final (what, id, fill) in <(String, String, void Function(Hub hub))>[
      ('a field', 'field:station_header', (_) {}),
      (
        'things side by side',
        columns,
        (hub) => rowsOfTheTicket(
          hub,
          (rows) => [
            ...rows.where(isColumns),
            for (final row in rows)
              if (!isColumns(row)) row,
          ],
        ),
      ),
      ('a box', 'box:head', boxedHead),
    ]) {
      testWidgets('does not open by a tap on an arrow of it that is gray: $what', (tester) async {
        await showLayouts(tester, fill: fill);
        final up = key('up:$id');
        expect(tester.widget<IconButton>(up).onPressed, isNull);
        final shut = tester.getSize(key('element:$id')).height;
        // (on the arrow, and at its edge, where nothing of it is drawn)
        for (final at in [tester.getCenter(up), tester.getTopLeft(up) + const Offset(1, 1)]) {
          await tester.tapAt(at);
          await tester.pumpAndSettle();
          expect(tester.getSize(key('element:$id')).height, shut, reason: '$at');
        }

        await tester.tap(head(id));
        await tester.pumpAndSettle();
        expect(tester.getSize(key('element:$id')).height, greaterThan(shut), reason: 'the rest of the row opens it');
      });
    }

    // Beside its name stood three buttons more: on a phone a row of columns in a box read "3-…", and a tap in its
    // middle gave it another column.
    const box = 'box:head';
    Finder rowOf(String id) => key('element:$id');
    for (final (button, says, row, gone, stays) in <(String, String, String, Finder, Finder)>[
      ('grid-add-col:$columns', 'Add column', columns, key('grid-add-col:$columns'), find.textContaining('Col 4 · ')),
      ('grid-unsplit:$columns', 'Unsplit to full-width rows', columns, rowOf(columns), rowOf('field:ticket_number')),
      ('extract:$columns', 'Move out of box', columns, key('extract:$columns'), rowOf(columns)),
      ('box-unbox:$box', 'Unbox (keep elements)', box, rowOf(box), rowOf(columns)),
      ('delete:$box', 'Remove', box, rowOf(box), rowOf('field:ticket_number')),
    ]) {
      testWidgets('on a phone what changes its shape stands in its settings, and not beside its name: $says', (
        tester,
      ) async {
        await showLayouts(tester, size: phone, fill: boxedHead);
        await reach(tester, rowOf(row));
        expect(key(button), findsNothing);
        await tester.tap(head(row));
        await tester.pumpAndSettle();
        await reach(tester, key(button));
        expect(find.descendant(of: key(button), matching: find.text(says)), findsOneWidget);

        await tester.tap(key(button));
        await tester.pumpAndSettle();
        await reach(tester, stays);
        expect(gone, findsNothing);
      });
    }

    testWidgets('and beside its name where there is room', (tester) async {
      await showLayouts(tester, fill: boxedHead);
      for (final button in const ['grid-add-col:$columns', 'grid-unsplit:$columns', 'extract:$columns']) {
        expect(tester.widget(key(button)), isA<IconButton>());
      }
      for (final button in const ['box-unbox:box:head', 'delete:box:head']) {
        expect(tester.widget(key(button)), isA<IconButton>());
      }
    });

    // The row whose settings fold as a field leaves it stands one further down from then on, and was asked where it
    // stands before it had its place there: the page broke (until 2027-01-01). What was moved stands over what it was
    // in, whose head may be far over the top of the screen: the list goes there with it.
    for (final (what, field, from) in const [
      ('a field out of its box', 'field:course', box),
      ('a field out of its row of columns', 'field:ticket_number', columns),
      ('a row of columns out of its box', columns, box),
    ]) {
      for (final size in const [tablet, phone]) {
        testWidgets('$what: it stands before that one, in view, its settings out (${size.width.round()} wide)', (
          tester,
        ) async {
          await showLayouts(tester, size: size, fill: from == box ? boxedHead : null);
          await reach(tester, rowOf(from));
          final inside = find.descendant(of: rowOf(from), matching: rowOf(field));
          await tester.tap(find.descendant(of: inside, matching: find.byType(InkWell)).first);
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(tester.element(key('extract:$field'))); // (its button at the top of the list)
          await tester.pump();

          await tester.tap(key('extract:$field'));
          for (var n = 0; n < 20; n++) {
            await tester.pump(const Duration(milliseconds: 20));
            expect(tester.takeException(), isNull);
          }
          await tester.pumpAndSettle();
          expect(inside, findsNothing);
          expect(missing(head(field).hitTestable()), isFalse, reason: 'where it went is seen');
          final set = field == columns ? key('grid-unsplit:$columns') : key('size-slider:$field');
          expect(find.descendant(of: rowOf(field), matching: set), findsOneWidget);
          await reach(tester, rowOf(from));
          final ids = [
            for (final row in find.byType(Card, skipOffstage: false).evaluate())
              if (row.widget.key case ValueKey<String>(:final value)
                  when {'element:$field', 'element:$from'}.contains(value))
                value,
          ];
          expect(ids, ['element:$field', 'element:$from']);
        });
      }
    }

    testWidgets('in a box stands as far from the next as any other does', (tester) async {
      await showLayouts(tester, fill: boxedHead);
      Rect drawn(String id) =>
          tester.getRect(find.descendant(of: rowOf(id), matching: find.byType(Material, skipOffstage: false)).first);
      final rows = [
        for (final id in const ['field:station_header', columns, 'field:server', 'field:course']) drawn(id),
      ];
      expect([for (var n = 1; n < rows.length; n++) rows[n].top - rows[n - 1].bottom], [4, 4, 4]);
    });

    testWidgets('a row added above the one that is open folds that one', (tester) async {
      await showLayouts(tester);
      await reach(tester, rowOf(dishes));
      await tester.tap(head(dishes));
      await tester.pumpAndSettle();
      await reach(tester, key('down:$columns')); // (the row worked on last is the one a new row comes under)
      await tester.tap(key('down:$columns'));
      await tester.pumpAndSettle();
      await reach(tester, key('layout-element-add'));
      await tester.tap(key('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(key('add-kind:divider'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await reach(tester, rowOf(dishes));
      expect(key('size-slider:$dishes'), findsNothing);
    });

    testWidgets('hidden, it says so in the place of how it is set', (tester) async {
      await showLayouts(tester, fill: boxedHead);
      for (final row in const [columns, box]) {
        Finder hidden() => find.descendant(of: head(row), matching: find.text('Hidden'));
        await reach(tester, rowOf(row));
        expect(hidden(), findsNothing, reason: row);
        await tester.tap(key('toggle:$row'));
        await tester.pumpAndSettle();
        expect(hidden(), findsOneWidget, reason: row);
      }
    });

    testWidgets('unfolds its settings under its line, and folds them back', (tester) async {
      await showLayouts(tester);
      await reach(tester, key('element:$dishes'));
      final shut = tester.getSize(key('element:$dishes')).height;
      FoldArrow arrow() => tester.widget(find.descendant(of: key('element:$dishes'), matching: find.byType(FoldArrow)));
      expect(arrow().out, isFalse);
      expect(find.descendant(of: key('element:$dishes'), matching: find.byType(Unfold)), findsOneWidget);
      expect(key('size-slider:$dishes'), findsNothing, reason: 'shut, its settings are not built');

      await tester.tap(head(dishes));
      await tester.pump();
      expect(arrow().out, isTrue);
      await tester.pump(const Duration(milliseconds: 80));
      final midway = tester.getSize(key('element:$dishes')).height;
      await tester.pumpAndSettle();
      final open = tester.getSize(key('element:$dishes')).height;
      expect(open, greaterThan(shut + 100));
      expect(midway, inExclusiveRange(shut, open), reason: 'its edge comes down: it is not there at once');
      expect(key('size-slider:$dishes'), findsOneWidget);

      await tester.tap(head(dishes));
      await tester.pump();
      expect(arrow().out, isFalse);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getSize(key('element:$dishes')).height, inExclusiveRange(shut, open));
      await tester.pumpAndSettle();
      expect(tester.getSize(key('element:$dishes')).height, shut);
      expect(key('size-slider:$dishes'), findsNothing);
    });

    testWidgets('tapped under an open one, stays under the finger while that one folds', (tester) async {
      // (docs/motion.md, "What was tapped stays under the finger": the list goes back by what folds above)
      await showLayouts(tester, size: phone);
      await reach(tester, key('element:$dishes'));
      final shut = tester.getSize(key('element:$dishes')).height;
      await tester.tap(head(dishes));
      await tester.pumpAndSettle();
      final lost = tester.getSize(key('element:$dishes')).height - shut;
      expect(lost, greaterThan(100));

      const below = 'field:bottom_rule';
      await reach(tester, key('element:$below'));
      final position = editorScroll(tester).position;
      final from = position.pixels;
      expect(from, greaterThan(lost), reason: 'the list is far enough down to go back by all of it');
      expect(
        tester.getTopLeft(key('element:$below')).dy,
        greaterThan(tester.getBottomLeft(key('element:$dishes')).dy - 1),
        reason: 'it is under the open row',
      );
      final was = tester.getTopLeft(head(below)).dy;

      await tester.tap(head(below));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getTopLeft(head(below)).dy, closeTo(was, 0.01), reason: 'frame $frame');
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(head(below)).dy, closeTo(was, 0.01));
      expect(from - position.pixels, greaterThanOrEqualTo(lost), reason: 'the list went back by what folded');
      expect(key('size-slider:$dishes'), findsNothing, reason: 'the row above is shut');
    });

    testWidgets('is there and gone at once on a device set to reduce motion', (tester) async {
      await showLayouts(tester, still: true);
      await reach(tester, key('element:$dishes'));
      final shut = tester.getSize(key('element:$dishes')).height;
      await tester.tap(head(dishes));
      await tester.pump();
      final open = tester.getSize(key('element:$dishes')).height;
      expect(open, greaterThan(shut + 100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getSize(key('element:$dishes')).height, open);
      await tester.tap(head(dishes));
      await tester.pump();
      expect(tester.getSize(key('element:$dishes')).height, shut);
    });

    testWidgets('has no arrow of its own: the app\'s one arrow turns, and nothing in the editor is ticked', (
      tester,
    ) async {
      for (final size in [tablet, phone]) {
        await tester.pumpWidget(const SizedBox());
        await showLayouts(tester, size: size);
        await reach(tester, key('element:$dishes'));
        await tester.tap(head(dishes));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.expand_less), findsNothing, reason: '$size');
        expect(find.byIcon(Icons.expand_more, skipOffstage: false), findsWidgets, reason: 'the arrow FoldArrow turns');
        expect(find.byType(FoldArrow, skipOffstage: false), findsWidgets);
        expect(find.byIcon(Icons.check), findsNothing, reason: '$size: what is picked is lit');
        expect(find.byType(SegmentedButton<bool>), findsNothing);
      }
    });

    testWidgets('a row of columns lights the sign of its settings while they are out', (tester) async {
      await showLayouts(tester);
      final grid = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return widget is Card && key is ValueKey<String> && key.value.startsWith('element:grid:');
      });
      await reach(tester, grid.first);
      final id = (tester.widget<Card>(grid.first).key! as ValueKey<String>).value.substring('element:'.length);
      final scheme = Theme.of(tester.element(grid.first)).colorScheme;
      Icon sign() => tester.widget(find.descendant(of: key('element:$id'), matching: find.byIcon(Icons.tune_outlined)));
      expect(sign().color, scheme.onSurfaceVariant);
      expect(key('grid-ratio:$id:equal'), findsNothing);
      final shut = tester.getSize(key('element:$id')).height;

      await tester.tap(find.descendant(of: key('element:$id'), matching: find.byIcon(Icons.tune_outlined)));
      await tester.pump();
      expect(sign().color, scheme.primary);
      await tester.pump(const Duration(milliseconds: 80));
      final midway = tester.getSize(key('element:$id')).height;
      await tester.pumpAndSettle();
      expect(midway, inExclusiveRange(shut, tester.getSize(key('element:$id')).height));
      expect(key('grid-ratio:$id:equal'), findsOneWidget);
    });

    testWidgets('a field inside a column unfolds its settings under its row, and they fold back as they were', (
      tester,
    ) async {
      await showLayouts(tester);
      final grid = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return widget is Card && key is ValueKey<String> && key.value.startsWith('element:grid:');
      });
      await reach(tester, grid.first);
      final id = (tester.widget<Card>(grid.first).key! as ValueKey<String>).value.substring('element:'.length);
      double tall() => tester.getSize(key('element:$id')).height;
      Finder inRow(String words) => find.descendant(of: key('element:$id'), matching: find.text(words));
      final shut = tall();
      expect(inRow('Full-width row'), findsNothing);

      await tester.tap(inRow('Ticket #'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final midway = tall();
      await tester.pumpAndSettle();
      final open = tall();
      expect(open, greaterThan(shut + 100));
      expect(midway, inExclusiveRange(shut, open), reason: 'its edge comes down: it is not there at once');
      expect(inRow('Full-width row'), findsOneWidget);
      expect(inRow('Ticket #'), findsNWidgets(2), reason: 'its tile, and the head of its settings');

      // another field of the row: the same room with its settings in it
      await tester.tap(inRow('Sent time'));
      await tester.pump();
      expect(inRow('Sent time'), findsNWidgets(2));
      expect(inRow('Ticket #'), findsOneWidget);
      await tester.pumpAndSettle();
      final other = tall();

      // put away: they fold with the field's name still on them
      await tester.tap(inRow('Sent time').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tall(), inExclusiveRange(shut, other));
      expect(inRow('Sent time'), findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(tall(), shut);
      expect(inRow('Full-width row'), findsNothing);
    });

    testWidgets('is of one roundness whichever kind it is, and the ring of the row worked on changes no shape', (
      tester,
    ) async {
      await showLayouts(tester, family: 'bill');
      // a field's row: no ring until it is the one worked on, and the same corners with it
      await reach(tester, key('element:field:restaurant_address'));
      final rest = card(tester, 'field:restaurant_address').shape! as RoundedRectangleBorder;
      expect(rest.side, BorderSide.none);
      await tester.tap(head('field:restaurant_address'));
      await tester.pumpAndSettle();
      final worked = card(tester, 'field:restaurant_address').shape! as RoundedRectangleBorder;
      expect(worked.side.style, BorderStyle.solid);
      expect(worked.borderRadius, rest.borderRadius);

      // a box is added, so that all three kinds of row are there
      await reach(tester, key('layout-element-add'));
      await tester.tap(key('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(key('add-kind:box'));
      await tester.pumpAndSettle();

      Future<String> first(String kind) async {
        final rows = find.byWidgetPredicate((widget) {
          final key = widget.key;
          return widget is Card && key is ValueKey<String> && key.value.startsWith('element:$kind');
        });
        await reach(tester, rows.first);
        return (tester.widget<Card>(rows.first).key! as ValueKey<String>).value.substring('element:'.length);
      }

      for (final kind in ['field:', 'grid:', 'box-']) {
        final id = await first(kind);
        expect(radiusOf(card(tester, id)), 16, reason: id);
        expect(card(tester, id).clipBehavior, Clip.antiAlias, reason: '$id: what unfolds in it is cut at its corners');
      }
    });

    testWidgets('a layout\'s matching rules unfold under it, their button the same sign open and shut', (tester) async {
      await showLayouts(tester);
      final other = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('profile:') && key.value != 'profile:ticket-default';
      });
      await tester.tap(other.first);
      await tester.pumpAndSettle();
      if (key('toggle-match-rules').evaluate().isEmpty) return; // (a layout of the hub's own has no rules to edit)
      Icon sign() => tester.widget(find.descendant(of: key('toggle-match-rules'), matching: find.byType(Icon)));
      expect(sign().icon, Icons.tune_outlined);
      await tester.tap(key('toggle-match-rules'));
      await tester.pumpAndSettle();
      expect(sign().icon, Icons.tune_outlined);
      expect(find.text('Hide when used'), findsOneWidget);
    });
  });

  group('on a phone', () {
    testWidgets('Edit and Preview are the app\'s buttons for one of two, with no tick', (tester) async {
      await showLayouts(tester, size: phone);
      expect(tester.widget(key('layout-mobile-view')), isA<ExpressiveButtonGroup<bool>>());
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(tester.widget<ExpressiveButtonGroup<bool>>(key('layout-mobile-view')).selected, isFalse);
      // they take the width of the phone between its margins
      final buttons = tester.getRect(key('layout-mobile-view'));
      expect((buttons.left, buttons.right), (12, phone.width - 12));

      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(tester.widget<ExpressiveButtonGroup<bool>>(key('layout-mobile-view')).selected, isTrue);
      expect(find.descendant(of: key('layout-mobile-view'), matching: find.byIcon(Icons.check)), findsNothing);
      expect(tester.getRect(key('layout-mobile-view')), buttons, reason: 'the buttons stand still');
      expect(key('layout-live-paper'), findsOneWidget);
    });

    testWidgets('the paper comes up over the editor, which is kept as it was under it', (tester) async {
      await showLayouts(tester, size: phone);
      expect(find.byType(ComesOver), findsOneWidget);
      expect(key('layout-live-paper'), findsNothing, reason: 'no paper is drawn until it is asked for');

      // down the editor, with a row open
      await reach(tester, key('element:$dishes'));
      await tester.tap(head(dishes));
      await tester.pumpAndSettle();
      await reach(tester, key('size-slider:$dishes'));
      final at = editorScroll(tester).position.pixels;
      expect(at, greaterThan(200));

      await tester.tap(find.text('Preview'));
      await tester.pump();
      // the paper feeds as its pane comes up
      expect(raised(tester), greaterThan(0));
      await tester.pumpAndSettle();
      expect(raised(tester), 0);
      expect(key('layout-live-paper'), findsOneWidget);
      expect(key('size-slider:$dishes'), findsNothing, reason: 'the editor is under the paper');
      expect(find.byKey(const ValueKey('size-slider:$dishes'), skipOffstage: false), findsOneWidget);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(key('layout-live-paper'), findsNothing);
      expect(editorScroll(tester).position.pixels, at, reason: 'scrolled where it was');
      expect(key('size-slider:$dishes'), findsOneWidget, reason: 'the row that was open is open');
    });

    testWidgets('nothing runs off a small phone with large type, editing or looking at the paper', (tester) async {
      await showLayouts(tester, size: smallPhone, scale: 1.3);
      await reach(tester, key('element:$dishes'));
      await tester.tap(head(dishes));
      await tester.pumpAndSettle();
      await editorScroll(tester).position.moveTo(editorScroll(tester).position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      final paper = tester.getRect(key('layout-live-paper'));
      expect(paper.left, greaterThanOrEqualTo(0));
      expect(paper.right, lessThanOrEqualTo(smallPhone.width));
      await tester.tap(key('scenario:delivery'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
