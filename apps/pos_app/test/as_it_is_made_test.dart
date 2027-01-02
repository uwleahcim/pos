// What the sheet of a dish shows lit is what the kitchen makes (docs/modifiers.md, "A question of which nothing is
// said"). The hub makes a dish as the menu serves it wherever a line says nothing: with white rice, medium hot, all six
// things of a platter. A line of the website names only what the customer picked, and one rung in here says it all: the
// sheet reads the first as the hub does, and never leaves the second with nothing said by accident.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/choosing.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show rest;
import 'golden_contract_test.dart' show golden, part, rows;
import 'hub.dart';
import 'item_sheet_test.dart' show gtc;

/// General Tso's Chicken in full: a spice nobody has to pick (medium), a rice somebody has to (white), and add-ons.
ItemDetail _dish() => ItemDetail.fromJson(fixture('item_gtc'));

/// A question called [name] that the dish answers itself with what it [comesWith], and that may be answered with
/// something [else_].
GroupDetail _asked(
  String name, {
  int least = 0,
  int? most = 1,
  bool several = false,
  List<String> comesWith = const [],
  List<String> else_ = const [],
}) => GroupDetail(
  groupId: name,
  name: name,
  minSelect: least,
  maxSelect: most,
  allowQuantity: several,
  options: [
    for (final one in comesWith)
      OptionDetail(optionId: one, name: one, price: '0.00', isDefault: true, status: 'available'),
    for (final one in else_)
      OptionDetail(optionId: one, name: one, price: '0.00', isDefault: false, status: 'available'),
  ],
);

void main() {
  /// What [choices] have of [asked], as its buttons read.
  String says(GroupDetail asked, Choices choices) => [
    for (final id in choices.selections[asked.groupId] ?? const <String>[])
      [
        if (choices.prefixes[id] case final word?) instructions[word],
        if (choices.qty(id) > 1) '${choices.qty(id)}x',
        id,
      ].join(' '),
  ].join(' and ');

  group('a line that says nothing of a question', () {
    test('has the answer the dish comes with, and what the line does say stands', () {
      final line = LineRequest(
        variantId: 'GTC:quart',
        selections: {
          'addons': ['addons:shrimp'],
          'spice': ['spice:mild'],
        },
      );
      expect(choicesMissing(_dish().groups, line), ['Choose rice']);
      fillUnsaid(_dish().groups, line);
      expect(line.selections, {
        'addons': ['addons:shrimp'],
        'spice': ['spice:mild'],
        'rice': ['rice:white'],
      });
      expect(choicesMissing(_dish().groups, line), isEmpty);
    });

    // backend/tests/contract/golden.json, "unsaid": the hub's own reading of a line as the website sends it
    test('is what the hub makes of it and sells it for, down through the dishes on it', () {
      List<String> sorted(Object? selections) => [for (final one in selections as List) '$one']..sort();
      final cases = part(golden(), 'unsaid');
      final dish = ItemDetail.fromJson(part(cases, 'dish'));
      final wrong = <String>[];
      for (final c in rows(cases['cases'])) {
        final line = LineRequest.fromJson(part(c, 'request'));
        fillUnsaid(dish.groups, line);
        final price = localPrice(dish.name, dish.variants, dish, line);
        final here = '${sorted(line.selectionsJson())} at ${price.unitPrice} ${price.problems}';
        final hub = '${sorted(c['made'])} at ${c['unit_price']} []';
        if (here != hub) wrong.add('${c['name']}:\n  $here here\n  $hub on the hub');
      }
      expect(wrong, isEmpty);
    });
  });

  // Of a question of which a line says nothing the hub makes what the dish comes with: so what was taken off came back in
  // the kitchen, and the sheet showed nothing lit.
  group('what a dish comes with, taken off', () {
    /// What stands on the line after each of the [taps] on the answers of [asked].
    List<String> after(GroupDetail asked, List<String> taps) {
      final choices = defaultChoices([asked]);
      return [
        for (final tapped in taps)
          () {
            choices.tap(asked, asked.options.firstWhere((o) => o.optionId == tapped));
            return says(asked, choices);
          }(),
      ];
    }

    test('is said on a question with one answer that nobody has to give, and a second tap brings it back', () {
      final sauce = _asked('sauce', comesWith: ['duck'], else_: ['plum']);
      expect(after(sauce, ['duck', 'duck', 'duck']), ['No duck', 'duck', 'No duck']);
      expect(after(sauce, ['plum']), ['plum']);
      expect(after(sauce, ['duck', 'plum']), ['No duck', 'plum']);
      // another answer taken off: the dish has the one it comes with again, and not none
      expect(after(sauce, ['plum', 'plum']), ['plum', 'duck']);
    });

    test('is said on one with several, once nothing else says it', () {
      final extras = _asked('extras', most: null, comesWith: ['cookie', 'tea'], else_: ['orange']);
      // (the hub reads a cookie that is missing beside the tea as "NO cookie" by itself)
      expect(after(extras, ['cookie', 'tea', 'tea']), ['tea', 'No tea', 'tea']);
      expect(after(extras, ['cookie', 'tea', 'cookie']), ['tea', 'No tea', 'No tea and cookie']);
      expect(after(extras, ['cookie', 'orange', 'tea', 'orange']), ['tea', 'tea and orange', 'orange', 'No cookie']);
    });

    test('is asked for again on one that has to be answered, and nothing comes back by itself', () {
      final rice = _asked('rice', least: 1, comesWith: ['white'], else_: ['brown']);
      expect(after(rice, ['white', 'brown', 'brown']), ['white', 'brown', 'brown']);
      final two = _asked('two', least: 2, most: 2, comesWith: ['wings', 'ribs'], else_: ['rolls']);
      expect(after(two, ['wings', 'ribs', 'rolls']), ['ribs', '', 'rolls']);
    });

    test('is not made up where a dish comes with nothing', () {
      final add = _asked('add', most: null, else_: ['shrimp', 'egg']);
      expect(after(add, ['shrimp', 'egg', 'shrimp', 'egg']), ['shrimp', 'shrimp and egg', 'egg', '']);
    });

    test('one fewer of the last one is the same as taking it off', () {
      final extras = _asked('extras', most: null, several: true, comesWith: ['cookie']);
      final choices = defaultChoices([extras])..tap(extras, extras.options.single);
      expect(says(extras, choices), '2x cookie');
      choices.removeOne(extras, 'cookie');
      expect(says(extras, choices), 'cookie');
      choices.removeOne(extras, 'cookie');
      expect(says(extras, choices), 'No cookie');
    });
  });

  // A tap on one that said "No" did nothing: where the platter's six have one off, on add-ons, and on the rice.
  group('a choice left off, and tapped', () {
    /// What stands on the line with [id] left off, and then after each of the [taps].
    List<String> leftOff(GroupDetail asked, String id, List<String> taps) {
      OptionDetail one(String id) => asked.options.firstWhere((o) => o.optionId == id);
      final choices = defaultChoices([asked])..mark(asked, one(id), 'no');
      return [
        says(asked, choices),
        for (final tapped in taps)
          () {
            choices.tap(asked, one(tapped));
            return says(asked, choices);
          }(),
      ];
    }

    test('is back where the dish comes with it, if its place is still free', () {
      final platter = _asked('platter', least: 2, most: 2, several: true, comesWith: ['wings', 'ribs']);
      expect(leftOff(platter, 'ribs', ['ribs']), ['wings and No ribs', 'wings and ribs']);
      // (a second portion of wings has the ribs' place)
      expect(leftOff(platter, 'ribs', ['wings', 'ribs']), [
        'wings and No ribs',
        '2x wings and No ribs',
        '2x wings and No ribs',
      ]);
    });

    test('goes off the line where the dish does not come with it', () {
      expect(leftOff(_asked('add', most: null, several: true, else_: ['shrimp']), 'shrimp', ['shrimp', 'shrimp']), [
        'No shrimp',
        '',
        'shrimp',
      ]);
    });

    test('is picked where the question has to be answered', () {
      expect(leftOff(_asked('rice', least: 1, comesWith: ['white'], else_: ['brown']), 'brown', ['brown']), [
        'No brown',
        'brown',
      ]);
    });
  });

  test('a dish picked as a choice comes with choices of its own, whether by a tap or with a word on it', () {
    final roll = OptionDetail(
      optionId: 'roll',
      name: 'Roll',
      price: '0.00',
      isDefault: false,
      status: 'available',
      groups: [
        _asked('dip', least: 1, comesWith: ['mustard'], else_: ['soy']),
      ],
    );
    final side = GroupDetail(groupId: 'side', name: 'Side', minSelect: 0, maxSelect: 1, options: [roll]);
    for (final (how, pick) in <(String, void Function(Choices))>[
      ('a tap', (choices) => choices.tap(side, roll)),
      ('extra', (choices) => choices.mark(side, roll, 'extra')),
    ]) {
      final choices = defaultChoices([side]);
      expect(choices.nested, isEmpty);
      pick(choices);
      expect(choices.nested['roll']?.selections, {
        'dip': ['mustard'],
      }, reason: how);
      expect(choicesMissing([side], choices), isEmpty, reason: how);
      // what was changed on it stands, whatever is said of the dish afterwards
      choices.inside('roll').selections['dip'] = ['soy'];
      choices.mark(side, roll, 'side');
      expect(choices.nested['roll']?.selections, {
        'dip': ['soy'],
      }, reason: how);
    }
  });

  group('the sheet of a dish', () {
    Finder choice(String option) => find.byKey(ValueKey('choice:$option@0'));
    ChoiceTile tile(WidgetTester tester, String option) => tester.widget<ChoiceTile>(choice(option));
    FilledButton button(WidgetTester tester, String label) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));
    String? waits(WidgetTester tester) {
      final words = find.byKey(const ValueKey('price-waits-for')).evaluate();
      return words.isEmpty ? null : (words.single.widget as Text).data;
    }

    /// The sheet of General Tso's Chicken, [detail] being all of it, opened on [initial] or for a new one; what it was
    /// closed with is in the list that comes back.
    Future<List<ChosenLine?>> open(WidgetTester tester, Terminal t, {ItemDetail? detail, ChosenLine? initial}) async {
      final closed = <ChosenLine?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => closed.add(
                await showDialog<ChosenLine>(
                  context: context,
                  builder: (_) => ItemSheet(api: t.api, entry: gtc(), detail: detail ?? _dish(), initial: initial),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      return closed;
    }

    // A line of the website with shrimp on it, and not a word of the rice it is made with. The sheet showed no rice
    // lit and asked for one until the hub had said its price: for good, where no hub answered.
    testWidgets('shows the rice of a line that does not say it, from its first frame, and with no hub', (tester) async {
      final near = Near();
      final t = await terminal(tester, near: near);
      t.hub.down = true;
      final said = LineRequest(
        variantId: 'GTC:quart',
        entryId: 'dinner:87',
        selections: {
          'addons': ['addons:shrimp'],
        },
      );
      final closed = await open(
        tester,
        t,
        initial: ChosenLine(name: "General Tso's Chicken (Quart)", request: said, qty: 1, note: ''),
      );
      await tester.pump(const Duration(milliseconds: 5));
      expect((tile(tester, 'rice:white').selected, tile(tester, 'spice:medium').selected), (true, true));
      expect((waits(tester), button(tester, 'Update').enabled), (null, true));
      await rest(tester);
      expect((waits(tester), button(tester, 'Update').enabled), (null, true));
      await tester.tap(choice('rice:brown'));
      await rest(tester);
      await tester.tap(find.text('Update'));
      await rest(tester);
      expect(closed.single?.request.selections, {
        'addons': ['addons:shrimp'],
        'spice': ['spice:medium'],
        'rice': ['rice:brown'],
      });
      expect(said.selections.keys, ['addons']); // the order's own copy is untouched
      await stop(tester);
      await tester.pump(const Duration(seconds: 3));
    });

    // All six things of the platter taken off by hand, and the hub, which is told nothing of them, priced the dish with
    // its six: Add stood there, and the platter came as it always does.
    testWidgets('waits for an answer to what was emptied by hand, whatever price the hub gives', (tester) async {
      final t = await terminal(tester);
      final wings = _asked('Two of these', least: 2, most: 2, comesWith: ['wings', 'ribs'], else_: ['rolls']);
      final plate = ItemDetail(item: 'GTC', name: "General Tso's Chicken", variants: gtc().variants, groups: [wings]);
      final closed = await open(tester, t, detail: plate);
      await rest(tester);
      expect((waits(tester), button(tester, 'Add').enabled), (null, true));
      for (final off in ['wings', 'ribs']) {
        await tester.tap(choice(off));
        await rest(tester);
      }
      expect((waits(tester), button(tester, 'Add').enabled), ('Choose two of these', false));
      for (final on in ['rolls', 'ribs']) {
        await tester.tap(choice(on));
        await rest(tester);
      }
      expect((waits(tester), button(tester, 'Add').enabled), (null, true));
      await tester.tap(find.text('Add'));
      await rest(tester);
      expect(closed.single?.request.selections, {
        'Two of these': ['rolls', 'ribs'],
      });
      await stop(tester);
    });

    testWidgets('says on the button that what the dish comes with is left off, and a second tap brings it back', (
      tester,
    ) async {
      final t = await terminal(tester);
      final plate = ItemDetail(
        item: 'GTC',
        name: "General Tso's Chicken",
        variants: gtc().variants,
        groups: [
          _asked('With it', most: null, several: true, comesWith: ['cookie']),
        ],
      );
      await open(tester, t, detail: plate);
      await rest(tester);
      final fewer = find.descendant(of: choice('cookie'), matching: find.byIcon(Icons.remove_circle_outline));
      (String, bool, int) stands() =>
          (tile(tester, 'cookie').name, tile(tester, 'cookie').selected, fewer.evaluate().length);
      expect(stands(), ('cookie', true, 1));
      await tester.tap(fewer);
      await rest(tester);
      expect(stands(), ('No cookie', true, 0)); // (there is no fewer than none)
      await tester.tap(choice('cookie'));
      await rest(tester);
      expect(stands(), ('cookie', true, 1));
      await stop(tester);
    });
  });
}
