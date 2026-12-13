import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';

import 'dish_languages_test.dart' show chinese, english, openDishes, pumpEditor, tapChip;
import 'hub.dart';
import 'print_layouts_test.dart' show byKey;

/// The two choices of the Dishes field of a ticket and of a pack sheet for a paper that prints both names of
/// a dish (docs/kitchen-names.md): "Side by side" or "Above and below", and "Chinese first" or "English
/// first". The hub lays out what prints; the sample this app draws first is held to the hub's by
/// golden_layouts_test.dart.

const beside = 'opt:field:dishes:names_stacked:false', stacked = 'opt:field:dishes:names_stacked:true';
const chineseFirst = 'opt:field:dishes:english_first:false', englishFirst = 'opt:field:dishes:english_first:true';
const choices = [beside, stacked, chineseFirst, englishFirst];

ChoiceChip chip(WidgetTester tester, String key) => tester.widget<ChoiceChip>(byKey(key));

/// Which side of each choice is picked: (above and below, English first).
(bool, bool) picked(WidgetTester tester) {
  expect(chip(tester, beside).selected, isNot(chip(tester, stacked).selected));
  expect(chip(tester, chineseFirst).selected, isNot(chip(tester, englishFirst).selected));
  return (chip(tester, stacked).selected, chip(tester, englishFirst).selected);
}

/// The lines of a sample paper from its first dish on that are of a dish's name: the dish's own line
/// (`1 x ...`) and the name that stands under it, without the seat mark. Not its choices and notes.
List<String> names(List<PaperStep> steps) {
  final seat = RegExp(r' \[(s|BAG )\d\]$');
  final out = <String>[];
  for (final step in steps) {
    if (step.kind != 'line' || step.text.contains('Chopsticks')) continue;
    final dish = step.text.contains(' x ');
    final under = out.isNotEmpty && step.text.startsWith('  ') && !RegExp(r'^ +(\+|\*\*) ').hasMatch(step.text);
    if (dish || under) out.add(step.text.replaceFirst(seat, ''));
  }
  return out;
}

LayoutProfile arranged(String id, {bool stacked = false, bool englishFirst = false, bool? chinese}) {
  final profile = PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts()).profiles.firstWhere((p) => p.id == id);
  return profile.copyWith(
    elements: [
      for (final el in profile.elements)
        if (el.field == 'dishes')
          el.copyWith(
            options: {...el.options, 'names_stacked': stacked, 'english_first': englishFirst, 'show_chinese': ?chinese},
          )
        else
          el,
    ],
  );
}

void main() {
  group('the two names of a dish, arranged', () {
    test('side by side or one over the other, either language first', () {
      const both = {'show_english': true, 'show_chinese': true};
      (String, String?) said(Map<String, dynamic> more) =>
          dishNames({...both, ...more}, 'GEN TSO CHK', '左宗鸡', tail: ' (Qt)');
      expect(said(const {}), ('左宗鸡 GEN TSO CHK (Qt)', null));
      expect(said(const {'english_first': true}), ('GEN TSO CHK 左宗鸡 (Qt)', null));
      // one over the other is each language's line as it prints alone
      expect(said(const {'names_stacked': true}), ('左宗鸡 (Qt)', 'GEN TSO CHK (Qt)'));
      expect(said(const {'names_stacked': true, 'english_first': true}), ('GEN TSO CHK (Qt)', '左宗鸡 (Qt)'));
      // what a hub from before the choices keeps (neither said) is side by side, the Chinese first
      expect(dishNames(const {}, 'GEN TSO CHK', '左宗鸡'), ('左宗鸡 GEN TSO CHK', null));
    });

    test('one language is that language however two names are arranged', () {
      for (final how in const [
        <String, dynamic>{},
        {'english_first': true},
        {'names_stacked': true},
        {'names_stacked': true, 'english_first': true},
      ]) {
        expect(dishNames({...how, 'show_chinese': false}, 'GEN TSO CHK', '左宗鸡', tail: ' (Qt)'), (
          'GEN TSO CHK (Qt)',
          null,
        ));
        expect(dishNames({...how, 'show_english': false}, 'GEN TSO CHK', '左宗鸡', tail: ' (Qt)'), ('左宗鸡 (Qt)', null));
        // a dish with one name for its ticket has nothing to arrange: one line on every paper
        expect(dishNames(how, 'CAL ROLL', ''), ('CAL ROLL', null));
        expect(dishNames(how, 'Egg roll', '蛋卷', both: false), ('蛋卷', null));
      }
    });
  });

  group('the choices', () {
    testWidgets('Dishes has the two under "Both names", side by side and the Chinese first as it starts', (
      tester,
    ) async {
      await pumpEditor(tester);
      await openDishes(tester);
      expect(find.text('Both names'), findsOneWidget);
      for (final (key, words) in const [
        (beside, 'Side by side'),
        (stacked, 'Above and below'),
        (chineseFirst, 'Chinese first'),
        (englishFirst, 'English first'),
      ]) {
        expect(find.descendant(of: byKey(key), matching: find.text(words)), findsOneWidget);
        expect(chip(tester, key).onSelected, isNotNull);
      }
      expect(picked(tester), (false, false));
      // each choice is a pair on a line of its own, under the switches, and its two sides stand side by side
      expect(tester.getTopLeft(byKey(beside)).dy, tester.getTopLeft(byKey(stacked)).dy);
      expect(tester.getTopLeft(byKey(chineseFirst)).dy, tester.getTopLeft(byKey(englishFirst)).dy);
      expect(tester.getTopLeft(byKey(chineseFirst)).dy, greaterThan(tester.getBottomLeft(byKey(beside)).dy));
      expect(tester.getTopLeft(byKey(beside)).dy, greaterThan(tester.getBottomLeft(byKey(english)).dy));
      // drawn as the app's other one-of-several chips are (the sides a field prints on): no check mark
      final side = tester.widget<ChoiceChip>(byKey('align:field:dishes:left'));
      for (final key in choices) {
        expect((chip(tester, key).showCheckmark, chip(tester, key).avatar), (side.showCheckmark, side.avatar));
        expect(tester.getSize(byKey(key)).height, tester.getSize(byKey('align:field:dishes:left')).height);
      }
      expect(ChipTheme.of(tester.element(byKey(beside))).showCheckmark, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap arranges the names on the paper beside it, and the layout is saved that way', (tester) async {
      final t = await pumpEditor(tester);
      await openDishes(tester);
      expect(find.textContaining("1 x 左宗鸡 General Gao's Chicken (Qt)"), findsOneWidget);

      await tapChip(tester, englishFirst);
      expect(picked(tester), (false, true));
      expect(find.textContaining("1 x General Gao's Chicken 左宗鸡 (Qt)"), findsOneWidget);
      expect(find.textContaining('2 x Kung Pao Chicken 宫保鸡丁 (Pt)'), findsOneWidget);
      expect(find.textContaining('1 x 麻婆豆腐'), findsOneWidget); // (one name: nothing to turn round)

      await tapChip(tester, stacked);
      expect(picked(tester), (true, true));
      expect(find.textContaining("1 x General Gao's Chicken (Qt)"), findsOneWidget);
      expect(find.textContaining('  左宗鸡 (Qt)'), findsOneWidget);
      expect(find.textContaining("General Gao's Chicken 左宗鸡"), findsNothing);

      await tapChip(tester, chineseFirst);
      expect(picked(tester), (true, false));
      expect(find.textContaining('1 x 左宗鸡 (Qt)'), findsOneWidget);
      expect(find.textContaining("  General Gao's Chicken (Qt)"), findsOneWidget);
      // a tap on the side that is picked leaves it picked
      await tapChip(tester, chineseFirst);
      expect(picked(tester), (true, false));

      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();
      final kept = ((t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>()).firstWhere(
        (p) => p['id'] == 'ticket-default',
      );
      final field = (kept['elements'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['field'] == 'dishes');
      final options = field['options'] as Map;
      expect((options['names_stacked'], options['english_first']), (true, false));
      // (and nothing else of the field changed)
      expect((options['show_english'], options['show_chinese'], options['show_seats']), (true, true, true));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with one language on they stand greyed where they were, each on the side it was left on', (
      tester,
    ) async {
      await pumpEditor(tester);
      await openDishes(tester);
      await tapChip(tester, stacked);
      await tapChip(tester, englishFirst);
      Offset from(String key) => tester.getTopLeft(byKey(key)) - tester.getTopLeft(byKey(english));
      final stood = {for (final key in choices) key: from(key)};
      final high = tester.getSize(byKey(stacked));

      await tapChip(tester, english); // (Chinese alone)
      for (final key in choices) {
        expect(chip(tester, key).onSelected, isNull);
        expect(from(key), stood[key]);
      }
      expect(tester.getSize(byKey(stacked)), high);
      expect(picked(tester), (true, true));
      expect(find.textContaining('1 x 左宗鸡 (Qt)'), findsOneWidget);
      expect(find.textContaining("General Gao's Chicken"), findsNothing);
      // a tap on one of them changes nothing
      await tester.tap(byKey(beside), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(picked(tester), (true, true));

      // both again: the names are arranged as they were left
      await tapChip(tester, english);
      for (final key in choices) {
        expect(chip(tester, key).onSelected, isNotNull);
        expect(from(key), stood[key]);
      }
      expect(find.textContaining("1 x General Gao's Chicken (Qt)"), findsOneWidget);
      expect(find.textContaining('  左宗鸡 (Qt)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pack sheet has the same two choices', (tester) async {
      await pumpEditor(tester, paper: 'pack');
      await openDishes(tester, named: 'Dish checklist');
      expect(picked(tester), (false, false));
      expect(find.textContaining('[ ] 2 x 本楼捞面 House Lo Mein Tray'), findsOneWidget);
      await tapChip(tester, stacked);
      expect(find.textContaining('[ ] 2 x 本楼捞面'), findsOneWidget);
      expect(find.textContaining('  House Lo Mein Tray'), findsOneWidget);
      await tapChip(tester, englishFirst);
      expect(find.textContaining('[ ] 2 x House Lo Mein Tray'), findsOneWidget);
      expect(find.textContaining('  本楼捞面'), findsOneWidget);
      expect(find.textContaining('[ ] 2 x Cucumber Salad Tray'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hub from before the choices shows the two switches and no choice', (tester) async {
      await pumpEditor(tester, arrange: (hub) => hub.printLayouts = Hub.defaultPrintLayouts(dishArrangement: false));
      await openDishes(tester);
      expect(byKey(english), findsOneWidget);
      expect(byKey(chinese), findsOneWidget);
      expect(find.text('Both names'), findsNothing);
      for (final key in choices) {
        expect(byKey(key), findsNothing);
      }
      expect(find.textContaining("1 x 左宗鸡 General Gao's Chicken (Qt)"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (name, size, scale) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('a phone with large type', const Size(390, 844), 1.5),
      ('a tablet', const Size(1180, 820), 1.0),
    ]) {
      testWidgets('the choices fit on $name', (tester) async {
        await pumpEditor(tester, size: size, scale: scale);
        await openDishes(tester);
        await tapChip(tester, stacked);
        await tapChip(tester, englishFirst);
        expect(picked(tester), (true, true));
        await tapChip(tester, chinese); // (English alone: the choices are greyed, and still fit)
        expect(chip(tester, stacked).onSelected, isNull);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the sample paper this app draws', () {
    List<String> drawn(LayoutProfile profile, {String? kind}) =>
        names(buildInstantPreview(profile, const [], scenario: kind).expand((page) => page).toList());

    test('a ticket arranges the two names of each dish as its layout says', () {
      expect(drawn(arranged('ticket-default')), [
        "1 x 左宗鸡 General Gao's Chicken (Qt)",
        '2 x 宫保鸡丁 Kung Pao Chicken (Pt)',
        '1 x 麻婆豆腐', // (a dish whose ticket has a Chinese name alone: one line, however two are arranged)
      ]);
      expect(drawn(arranged('ticket-default', englishFirst: true)), [
        "1 x General Gao's Chicken 左宗鸡 (Qt)",
        '2 x Kung Pao Chicken 宫保鸡丁 (Pt)',
        '1 x 麻婆豆腐',
      ]);
      expect(drawn(arranged('ticket-default', stacked: true)), [
        '1 x 左宗鸡 (Qt)',
        "  General Gao's Chicken (Qt)",
        '2 x 宫保鸡丁 (Pt)',
        '  Kung Pao Chicken (Pt)',
        '1 x 麻婆豆腐',
      ]);
      expect(drawn(arranged('ticket-default', stacked: true, englishFirst: true)), [
        "1 x General Gao's Chicken (Qt)",
        '  左宗鸡 (Qt)',
        '2 x Kung Pao Chicken (Pt)',
        '  宫保鸡丁 (Pt)',
        '1 x 麻婆豆腐',
      ]);
      // one language prints by neither choice
      expect(
        drawn(arranged('ticket-default', stacked: true, englishFirst: true, chinese: false)),
        drawn(arranged('ticket-default', chinese: false)),
      );
    });

    test('the name under a dish is drawn as the dish is', () {
      final profile = arranged('ticket-default', stacked: true);
      final steps = buildInstantPreview(profile, const []).expand((page) => page).toList();
      final dish = steps.firstWhere((s) => s.text.startsWith('1 x 左宗鸡 (Qt)'));
      final under = steps[steps.indexOf(dish) + 1];
      expect(under.text, "  General Gao's Chicken (Qt)");
      expect(
        (under.big, under.size, under.bold, under.invert, under.align),
        (dish.big, dish.size, dish.bold, dish.invert, dish.align),
      );
    });

    test('a to-go ticket and a pack sheet arrange them too, and a dish with one name is one line', () {
      expect(drawn(arranged('ticket-default', stacked: true), kind: 'takeout'), [
        '1 x 左宗鸡 (Qt)',
        "  General Gao's Chicken (Qt)",
        '2 x Spicy Tuna Roll',
      ]);
      expect(drawn(arranged('ticket-default', englishFirst: true), kind: 'delivery'), [
        '1 x Beef Lo Mein 牛肉捞面 (Qt)',
        '2 x Scallion Pancakes 葱油饼',
      ]);
      expect(drawn(arranged('ticket-default', stacked: true, englishFirst: true), kind: 'bar'), [
        '2 x Lychee Martini',
        '1 x Sapporo Draft (20oz)',
      ]);
      expect(drawn(arranged('pack-default', stacked: true)), [
        '[ ] 2 x 本楼捞面',
        '  House Lo Mein Tray',
        '[ ] 1 x 左宗鸡',
        "  General Gao's Chicken Tray",
        '[ ] 2 x Cucumber Salad Tray',
      ]);
    });
  });
}
