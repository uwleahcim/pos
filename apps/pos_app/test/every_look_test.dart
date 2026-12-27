import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart';

/// Every screen in every look and size (audit of 2026-12-24, round 6, eleventh part). The audit of the
/// app's look had said what it did not do: "Nothing was run. Dark mode and high contrast as drawn; iPad and
/// Mac reflow". This opens each screen and box of `every_look.dart` against the stand-in hub, filled, and
/// fails on anything Flutter reports while it draws: a row that spills over its edge, a list with no height
/// to stand in, a rule of a widget that was broken.
///
/// A test draws every letter as a square, wider than a device's letters, so a spill here is the harder case.
void main() {
  /// What the sweep reports that is known and left for a later part (the report of this part lists each
  /// with its picture). A fault put right is taken off this list; one that is not on it fails the sweep.
  const known = <String, Set<String>>{
    // 320 across with type at 1.3: another part of the audit has this one
    'small phone with large type': {'voids and comps'},
  };

  /// Opens [which] in [theme] at [look]; fails on anything reported that is not [known].
  Future<void> sweep(WidgetTester tester, Iterable<Scene> which, ThemeData theme, Look look, String kept) async {
    final found = <String, List<String>>{};
    for (final scene in which) {
      final reported = await draw(tester, scene, theme, look);
      if (reported.isNotEmpty) found[scene.name] = reported;
    }
    keep(kept, found);
    final fresh = {...found}..removeWhere((name, _) => known[look.name]?.contains(name) ?? false);
    expect(fresh, isEmpty, reason: listed(fresh));
  }

  group('every screen and box draws with nothing reported', () {
    // how a screen is laid out goes by its size and by high contrast, whose lines are thicker
    for (final look in sizes) {
      testWidgets(look.name, (tester) => sweep(tester, scenes, PosTheme.light(), look, look.name));
      testWidgets(
        '${look.name}, dark with high contrast',
        (tester) => sweep(tester, scenes, PosTheme.dark(highContrast: true), look, '${look.name}, high contrast'),
      );
    }

    testWidgets(
      'phone, light with high contrast',
      (tester) => sweep(tester, scenes, PosTheme.light(highContrast: true), phone, 'phone, light with high contrast'),
    );

    // and what the floor works on all evening is drawn in every colour of Display & theme, light and dark
    for (final MapEntry(key: name, value: theme) in looks().entries) {
      if (name.endsWith('high contrast')) continue;
      testWidgets(
        'the screens of the floor on a phone: $name',
        (tester) => sweep(tester, scenes.where((scene) => scene.service), theme, phone, name),
      );
    }

    // (a scene named for what stands under a box draws nothing of it if the words never come)
    testWidgets('the two states of Settings in the list say what they are named for', (tester) async {
      final said = <String, int>{};
      for (final (name, words) in [
        (
          'Settings, being set up, the hub has a screen of that name',
          'The hub already has a screen named Mikes-iPad-Pro',
        ),
        ('Settings, a line that is no address', 'Line 2 is not an address'),
      ]) {
        final scene = scenes.singleWhere((scene) => scene.name == name);
        for (final look in [phone, smallPhone]) {
          final reported = await draw(
            tester,
            scene,
            PosTheme.light(),
            look,
            drawn: () async => said['$name, ${look.name}'] = find.text(words).evaluate().length,
          );
          expect(reported, isEmpty);
        }
      }
      expect(said.values, [1, 1, 1, 1], reason: '$said');
    });

    test('the list is as long as it was', () {
      expect(scenes.length, greaterThanOrEqualTo(59));
      expect(scenes.where((scene) => scene.service).length, greaterThanOrEqualTo(23));
      expect((sizes.length, looks().length), (6, 20));
    });
  });

  // What the pictures showed that the sweep cannot: words too near the colour they stand on.
  group('words that stand on a colour can be read (4.5 to 1)', () {
    Scene named(String name) => scenes.singleWhere((scene) => scene.name == name);

    for (final MapEntry(key: name, value: theme) in looks().entries) {
      testWidgets("the server's name on a table of the floor: $name", (tester) async {
        final poor = <String>[];
        var seen = 0;
        final reported = await draw(
          tester,
          named('the floor'),
          theme,
          tabletSide,
          drawn: () async {
            final pills = find.byWidgetPredicate((w) => '${w.key}'.contains('table-server:'));
            for (final pill in tester.widgetList<Container>(pills)) {
              final ground = (pill.decoration! as BoxDecoration).color!;
              final ink = (pill.child! as Text).style!.color!;
              seen++;
              if (contrast(ink, ground) < 4.5) poor.add('${pill.key}: ${contrast(ink, ground).toStringAsFixed(2)}');
            }
          },
        );
        expect(reported, isEmpty);
        expect(seen, greaterThanOrEqualTo(3), reason: 'a table that sat, one that holds a course and one all fired');
        expect(poor, isEmpty);
      });

      testWidgets("a ticket's minutes on a kitchen screen: $name", (tester) async {
        final poor = <String>[];
        var seen = 0;
        final reported = await draw(
          tester,
          named('a kitchen screen'),
          theme,
          tabletSide,
          drawn: () async {
            Finder keyed(String start) => find.byWidgetPredicate((w) => '${w.key}'.contains(start));
            for (final id in ['o1', 'o2', 'o3', 'o8']) {
              final head = tester.widget<Container>(keyed('kitchen-head:$id:')).color!;
              final wash =
                  (tester.widget<Container>(keyed('kitchen-age-pill:$id:')).decoration! as BoxDecoration).color!;
              final ink = tester.widget<Text>(keyed('kitchen-age:$id:')).style!.color!;
              final ground = Color.alphaBlend(wash, head);
              seen++;
              if (contrast(ink, ground) < 4.5) poor.add('$id: ${contrast(ink, ground).toStringAsFixed(2)}');
            }
          },
        );
        expect(reported, isEmpty);
        expect(seen, 4, reason: 'a late ticket, one running out of time and two in good time');
        expect(poor, isEmpty);
      });
    }
  });

  // A sign is no word: it is seen at 3 to 1 against what it stands on (the pictures of the first sweep
  // measured the tick of the waste log at 2.9 to 1 on its card).
  group('a sign that stands on a colour can be seen (3 to 1)', () {
    Scene named(String name) => scenes.singleWhere((scene) => scene.name == name);

    for (final MapEntry(key: name, value: theme) in looks().entries) {
      testWidgets('the tick beside "Nothing wasted" in the waste log: $name', (tester) async {
        final apart = <double>[];
        final reported = await draw(
          tester,
          named('the waste log'),
          theme,
          phone,
          drawn: () async {
            final tick = find.byIcon(Icons.check_circle);
            final card = find.ancestor(of: tick, matching: find.byType(Material)).first;
            final ground = tester.widget<Material>(card).color!;
            apart.add(contrast(Color.alphaBlend(tester.widget<Icon>(tick).color!, ground), ground));
          },
        );
        expect(reported, isEmpty);
        expect(apart, hasLength(1), reason: 'the log of the sweep has nothing wasted in it');
        expect(apart.single, greaterThanOrEqualTo(3));
      });

      // The same pictures read 3.0 to 1 "on the round button of the list of checks" on a tablet. That was the
      // arrow of a row of the list lying under the button, measured against the button's colour. What stands
      // on a round button is its own sign and its own words, and those are held here as words are.
      testWidgets('what stands on the round buttons of the list of checks on a tablet: $name', (tester) async {
        final poor = <String>[];
        var seen = 0;
        final reported = await draw(
          tester,
          named('the list of checks'),
          theme,
          tabletSide,
          drawn: () async {
            for (final button in find.byType(FloatingActionButton).evaluate()) {
              final on = find.descendant(of: find.byWidget(button.widget), matching: find.byType(Material)).first;
              final ground = tester.widget<Material>(on).color!;
              final marks = find.descendant(of: find.byWidget(button.widget), matching: find.byType(RichText));
              for (final mark in tester.renderObjectList<RenderParagraph>(marks)) {
                // (an ink that lets the button show through is as near the button as it is drawn)
                final ink = Color.alphaBlend(mark.text.style!.color!, ground);
                seen++;
                if (contrast(ink, ground) < 4.5) {
                  poor.add('${mark.text.toPlainText()}: ${contrast(ink, ground).toStringAsFixed(2)}');
                }
              }
            }
          },
        );
        expect(reported, isEmpty);
        expect(seen, 4, reason: 'Tab and To go, each a sign and a word');
        expect(poor, isEmpty);
      });
    }
  });
}
