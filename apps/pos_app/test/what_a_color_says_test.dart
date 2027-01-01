import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/online_orders_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart' show questions;
import 'every_look.dart';
import 'hub.dart';
import 'lot_test.dart' as lot;
import 'move_lines_test.dart' show moveTo;
import 'online_status_test.dart' as online show silent;

/// What a colour says is the same in every palette (docs/one-look.md, "What a colour says"): the green of good
/// news, the amber of what somebody should look at and the red of trouble. A palette's third colour says
/// nothing. It was the green of good news while the app had one palette; the others gave it a colour of their
/// own, and in the first of them, crimson, a ticket that printed carried the mark of one that did not.

double hue(Color color) => HSVColor.fromColor(color).hue;

void main() {
  Scene named(String name) => [...scenes, ...questions].singleWhere((scene) => scene.name == name);

  for (final MapEntry(key: name, value: theme) in looks().entries) {
    testWidgets('good news is green, a warning amber and trouble red: $name', (tester) async {
      late Color good, look;
      await tester.pumpWidget(
        Theme(
          data: theme,
          child: Builder(
            builder: (context) {
              good = goodInk(context);
              look = markedInk(context);
              return const SizedBox();
            },
          ),
        ),
      );
      final colors = theme.extension<PosColors>()!;
      final trouble = theme.colorScheme.error;
      expect([
        for (final green in [good, colors.fired, colors.firedText, colors.firedBorder]) hue(green),
      ], everyElement(inInclusiveRange(100, 170)));
      expect([
        for (final amber in [look, colors.waiting, colors.waitingText, colors.waitingBorder]) hue(amber),
      ], everyElement(inInclusiveRange(20, 60)));
      expect(hue(trouble), anyOf(lessThan(20), greaterThan(340)));
      // and the inks are read on the page, on a card and on a card in a card
      for (final ground in [theme.colorScheme.surface, theme.colorScheme.surfaceContainerLow, colors.checkPaper]) {
        for (final ink in [good, look, trouble]) {
          expect(contrast(ink, ground), greaterThanOrEqualTo(4.5), reason: '$ink on $ground');
        }
      }
    });
  }

  test("a palette's third colour says nothing: these few set something apart with it", () {
    final said = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains(RegExp('[tT]ertiary')))
          file.path.replaceAll(r'\', '/'),
    ]..sort();
    expect(said, [
      'lib/screens/guest_display_screen.dart', // a shape behind the welcome
      'lib/screens/home_menu.dart', // the tiles of one section
      'lib/screens/kitchen_screen.dart', // CHANGED, beside VOID in white on black
      'lib/screens/online_orders_screen.dart', // New
      'lib/screens/print_layouts/box.dart', // a box in a layout
      'lib/screens/print_layouts/organizer.dart', // Customized
      'lib/screens/reservations_screen.dart', // online
      'lib/screens/rush.dart', // +15 min
      'lib/screens/theme.dart',
    ]);
  });

  /// The colours [of] finds in [scene], and the inks of good news and of a warning there.
  Future<({List<Color?> found, Color good, Color look})> drawnIn(
    WidgetTester tester,
    Scene scene,
    Iterable<Color?> Function() of,
  ) async {
    late ({List<Color?> found, Color good, Color look}) said;
    final reported = await draw(
      tester,
      scene,
      PosTheme.light(),
      phone,
      drawn: () async {
        final context = tester.element(find.byType(Scaffold).first);
        said = (found: of().toList(), good: goodInk(context), look: markedInk(context));
      },
    );
    expect(reported, isEmpty);
    return said;
  }

  group('in the green of good news', () {
    testWidgets('the tick of a ticket that printed', (tester) async {
      final said = await drawnIn(
        tester,
        named('the print log'),
        () => tester.widgetList<Icon>(find.byIcon(Icons.check_circle_outline)).map((icon) => icon.color),
      );
      expect(said.found, isNotEmpty);
      expect(said.found.toSet(), {said.good});
    });

    testWidgets('the tick of a menu that nothing is wrong with', (tester) async {
      final said = await drawnIn(
        tester,
        named('a menu with nothing wrong'),
        () => tester.widgetList<Icon>(find.byIcon(Icons.check_circle)).map((icon) => icon.color),
      );
      expect(said.found, [said.good]);
    });

    testWidgets('Comp, beside the red of Void, with a dish in hand', (tester) async {
      await lot.pumpOrder(tester);
      final (gesture, from) = await lot.pickUp(tester, 'Egg roll');
      BoxDecoration of(String id) => tester.widget<AnimatedContainer>(lot.target(id)).decoration! as BoxDecoration;
      expect(
        (of('comp').color, of('void').color),
        (PosColors.light.fired, Theme.of(tester.element(lot.target('void'))).colorScheme.errorContainer),
      );
      // filled in under the finger
      await moveTo(tester, gesture, from, tester.getCenter(lot.target('comp')));
      expect(of('comp').color, PosColors.light.firedText);
      await gesture.up();
      await tester.pumpAndSettle();
      await stop(tester);
    });
  });

  group('in the amber of what somebody should look at', () {
    testWidgets('a ticket that printed at the second try or at another printer', (tester) async {
      final said = await drawnIn(
        tester,
        named('the print log'),
        () => tester
            .widgetList<Icon>(find.byIcon(Icons.warning_amber_rounded))
            .where((icon) => icon.semanticLabel == 'Printed')
            .map((icon) => icon.color),
      );
      expect(said.found, isNotEmpty);
      expect(said.found.toSet(), {said.look});
    });

    testWidgets('a bag that came back', (tester) async {
      final said = await drawnIn(
        tester,
        named('the runs'),
        () =>
            tester.widgetList<Text>(find.textContaining('back', skipOffstage: false)).map((text) => text.style?.color),
      );
      expect(said.found, contains(said.look));
    });

    testWidgets('what is wrong with the online orders while they still arrive; red once none does', (tester) async {
      for (final urgent in [false, true]) {
        late ColorScheme scheme;
        final said = await drawnIn(
          tester,
          Scene(
            'online orders, ${urgent ? 'none arrive' : 'late'}',
            (t) => OnlineOrdersScreen(api: t.api),
            fill: (hub) => hub.online = Hub.onlineStatus(came: 2, placed: 2, trouble: [online.silent(urgent: urgent)]),
          ),
          () {
            final card = find.byKey(const ValueKey('online-trouble:not_answering'));
            scheme = Theme.of(tester.element(card)).colorScheme;
            return [tester.widget<Card>(card).color];
          },
        );
        expect(said.found.single, urgent ? scheme.errorContainer : PosColors.light.waiting);
      }
    });
  });
}
