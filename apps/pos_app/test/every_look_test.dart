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
    // 320 across with type at 1.3: another part of the audit has these
    'small phone with large type': {'the sold-out board', 'voids and comps'},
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

    test('the list is as long as it was', () {
      expect(scenes.length, greaterThanOrEqualTo(57));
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
}
