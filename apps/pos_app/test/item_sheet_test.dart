// A dish's sheet on a network that takes its time (docs/nothing-shifts.md, "What a tap opens"). That it comes up whole
// is held by boxes_open_test.dart; here is what it asks the hub for, and what it makes of an answer that comes late.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart' show unchosen;
import 'every_look.dart' show Look, macWide, openBox, opensBox, phone, rest, smallPhone, tabletSide;
import 'golden_contract_test.dart' show golden, part;
import 'hub.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// A hub that asks each size's price of the menu, and takes as long over one as a test says ([over]).
class Prices extends Near {
  final over = <String, Duration>{};

  @override
  Future<http.Response> answer(http.Request request) async {
    if (request.url.path != '/menu/price') return super.answer(request);
    asked.add(request.url.path);
    final size = (jsonDecode(request.body) as Map<String, dynamic>)['variant_id'] as String;
    await Future<void>.delayed(over[size] ?? const Duration(milliseconds: 10));
    return http.Response(
      jsonEncode({'name': size, 'unit_price': size == 'GTC:quart' ? '24.95' : '13.95', 'problems': <Object>[]}),
      200,
    );
  }
}

/// General Tso's Chicken as the menu lists it: a pint or a quart.
MenuEntry gtc() {
  final chefs = ((fixture('menu')['menus'] as List)[0]['sections'] as List)[1] as Map<String, dynamic>;
  return MenuEntry.fromJson((chefs['entries'] as List)[0] as Map<String, dynamic>);
}

/// Where the box stands. (A [Dialog] itself has the whole window.)
Rect theBox(WidgetTester tester) =>
    tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);

/// The test's window as [look] has it.
void sized(WidgetTester tester, Look look) {
  tester.view
    ..physicalSize = look.size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = look.type;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  setUpAll(deviceLetters); // what is in view hangs on how wide the words are
  /// The total the sheet stands at, beside its plus and minus.
  String? total(WidgetTester tester) {
    final row = find.ancestor(of: find.byTooltip('One more'), matching: find.byType(Row)).first;
    final said = find.descendant(of: row, matching: find.textContaining(r'$')).evaluate();
    return said.isEmpty ? null : (said.single.widget as Text).data;
  }

  Finder size(String name) => find.descendant(of: find.byType(ItemSheet), matching: find.byKey(ValueKey('size:$name')));

  testWidgets('the first price is asked for as soon as the dish is there: nobody is typing yet', (tester) async {
    final near = Near();
    final t = await terminal(tester, near: near);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc())),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump(); // the box is there and asks for the dish
    await tester.pump(const Duration(milliseconds: 10)); // the hub gives it
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    expect(total(tester), r'$26.95');
    await rest(tester);
    expect(near.asked.where((path) => path == '/menu/price'), hasLength(1));
    await stop(tester);
  });

  // With the word coming only when the question for the price had failed, the total read for up to two seconds as if
  // the hub had given it.
  testWidgets('in an outage the total says from the first moment that it is an estimate', (tester) async {
    final t = await terminal(tester, near: Near());
    t.hub.down = true;
    for (var lost = 0; lost < 2; lost++) {
      unawaited(t.api.health().then((_) {}, onError: (_) {}));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(t.api.connection.value.isOnline, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc(), detail: unchosen(const []))),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump(); // (a page's first frame is not on the screen yet)
    await tester.pump(const Duration(milliseconds: 5));
    expect((total(tester), find.text('estimated').evaluate().length), (r'$13.95', 1));
    await rest(tester);
    expect((total(tester), find.text('estimated').evaluate().length), (r'$13.95', 1));
    await stop(tester);
  });

  // The words that the hub would not price it, and a price beside them: which of the two is one to believe?
  testWidgets('what the hub would not price has no price until the hub gives one', (tester) async {
    final near = Near()..says['/menu/price'] = turnedAway(409, 'This size left the menu.');
    final t = await terminal(tester, near: near);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc())),
      ),
    );
    await openBox(tester);
    (int, String?, bool) stands() => (
      find.text('The price could not be read. The hub said: This size left the menu.').evaluate().length,
      total(tester),
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add')).enabled,
    );
    expect(stands(), (1, null, false));
    near.says.remove('/menu/price');
    await tester.tap(size('GTC:quart'));
    await tester.pump(const Duration(milliseconds: 100)); // the hub is not even asked yet
    expect(stands(), (1, null, false));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(stands(), (0, r'$26.95', true));
    await stop(tester);
  });

  // Quart, then Pint: the quart's price came last, and stood over the pint. It is what the line went on the check at
  // until the hub had priced the line itself.
  testWidgets('the price of a size picked before does not come over the one picked since', (tester) async {
    final hub = Prices()..over['GTC:quart'] = const Duration(seconds: 1);
    final t = await terminal(tester, near: hub);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc())),
      ),
    );
    await openBox(tester);
    expect(total(tester), r'$13.95');
    await tester.tap(size('GTC:quart'));
    await tester.pump(const Duration(milliseconds: 300)); // asked for, and on its way
    await tester.tap(size('GTC:pint'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 2));
    expect(hub.asked.where((path) => path == '/menu/price'), hasLength(3));
    expect(total(tester), r'$13.95');
    await stop(tester);
  });

  // A lunch special asks for its rice and its soup. Each stood in a line of its own under the total, and with one
  // picked the sheet was a line shorter: every other button of it moved under the finger, at every lunch special.
  for (final look in [phone, smallPhone, tabletSide]) {
    testWidgets(
      'the choices still to be made stand where the total will, and making them moves nothing: ${look.name}',
      (tester) async {
        const waits = {'spice': 'Choose spice level', 'rice': 'Choose rice'};
        final t = await terminal(tester, near: Near()..hub.mustChoose.addAll(waits));
        sized(tester, look);
        await tester.pumpWidget(
          MaterialApp(
            theme: PosTheme.light(),
            home: opensBox((_) => ItemSheet(api: t.api, entry: gtc(), detail: unchosen(['spice', 'rice']))),
          ),
        );
        await openBox(tester);
        final count = find.ancestor(of: find.byTooltip('One more'), matching: find.byType(Row)).first;
        final missing = find.byKey(const ValueKey('price-waits-for'));
        String says() => missing.evaluate().isEmpty ? '' : tester.widget<Text>(missing).data!;
        FilledButton add() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'));
        Map<String, Rect> places() => {
          'the box': theBox(tester),
          'the note': tester.getRect(find.byKey(const ValueKey('line-note'))),
          'the count': tester.getRect(count),
          'Add': tester.getRect(find.widgetWithText(FilledButton, 'Add')),
        };
        expect((says(), total(tester), add().onPressed), (waits.values.join('\n'), null, null));
        final (row, words) = (tester.getRect(count), tester.getRect(missing));
        expect(row.expandToInclude(words), row, reason: 'they stand in the row of the count, whole');

        for (final (choice, left) in [('rice:white', 'Choose spice level'), ('spice:mild', '')]) {
          final tile = find.byKey(ValueKey('choice:$choice@0'));
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          final before = places();
          await tester.tap(tile);
          await rest(tester);
          expect(says(), left);
          expect(places(), before, reason: '$choice was picked, and nothing moved');
        }
        expect(total(tester), r'$26.95');
        expect(add().onPressed, isNotNull);
        await stop(tester);
      },
    );
  }

  // Both stood under everything there is to pick: on every device the sheet of a dish with choices opened with neither
  // of them in view, with a grey Add, and with nothing in sight that said why.
  for (final look in [phone, smallPhone, tabletSide, macWide]) {
    testWidgets('how many, and what they come to, are in view however much there is to pick: ${look.name}', (
      tester,
    ) async {
      final t = await terminal(tester, near: Near()..hub.mustChoose['rice'] = 'Choose rice');
      sized(tester, look);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: opensBox((_) => ItemSheet(api: t.api, entry: gtc(), detail: unchosen(['rice']))),
        ),
      );
      await openBox(tester);
      expect(
        find.byKey(const ValueKey('line-note')).hitTestable(),
        findsNothing,
        reason: 'there is more than it shows',
      );
      expect(find.text('Choose rice').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('One more').hitTestable());
      await tester.pump();
      expect(find.text('2').hitTestable(), findsOneWidget);
      await stop(tester);
    });
  }

  // A small phone with its keyboard up has room for next to nothing: there the count goes with the rest again, and what
  // is typed has the room.
  testWidgets('a note is typed in plain sight on a small phone, and the keyboard takes nothing of it', (tester) async {
    final t = await terminal(tester, near: Near());
    sized(tester, smallPhone);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc())),
      ),
    );
    await openBox(tester);
    final note = find.byKey(const ValueKey('line-note'));
    await tester.ensureVisible(note);
    await tester.pumpAndSettle();
    await tester.enterText(note, 'cut in half');
    tester.view.viewInsets = const FakeViewPadding(bottom: 253);
    await tester.pumpAndSettle();
    expect(find.byTooltip('One more').hitTestable(), findsNothing);
    await tester.ensureVisible(note); // (as the box does by itself with the next letter)
    await tester.pumpAndSettle();
    final (box, sheet) = (tester.getRect(note), theBox(tester));
    expect(sheet.bottom, lessThanOrEqualTo(smallPhone.size.height - 253));
    expect(sheet.contains(box.topLeft) && sheet.contains(box.bottomRight), isTrue, reason: '$box in $sheet');
    expect(note.hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(note).controller!.text, 'cut in half');
    expect(tester.testTextInput.hasAnyClients, isTrue, reason: 'the keyboard is still its own');
    await stop(tester);
  });

  // The words that a change of a dish the kitchen has voids it stood under the note and the count, at the very end.
  testWidgets('what a change of a sent dish does is read before anything is changed', (tester) async {
    const sent = 'Already sent to the kitchen: updating voids it and fires the new one.';
    final t = await terminal(tester, near: Near());
    sized(tester, phone);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc(), warning: sent)),
      ),
    );
    await openBox(tester);
    expect(find.text(sent).hitTestable(), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a line of a size that has left the menu since opens all the same, and says what the hub says', (
    tester,
  ) async {
    final t = await terminal(tester);
    t.hub.refusePrice = 'GTC:half is not on the menu any more';
    final initial = ChosenLine(
      name: "General Tso's Chicken (Half)",
      request: LineRequest(variantId: 'GTC:half', entryId: 'dinner:87'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox(
          (_) =>
              ItemSheet(api: t.api, entry: gtc(), detail: ItemDetail.fromJson(fixture('item_gtc')), initial: initial),
        ),
      ),
    );
    await openBox(tester);
    expect(find.byKey(const ValueKey('price-not-read')), findsOneWidget);
    expect(total(tester), isNull);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Update')).onPressed, isNull);
    await stop(tester);
  });

  // The sheet of a dish that comes with another had a grey Done and said nowhere what it waited for.
  group('The choices of a dish that comes with another', () {
    OptionDetail asking(List<String> groups) => OptionDetail(
      optionId: 'entree:gtc',
      name: "General Tso's Chicken",
      price: '0.00',
      isDefault: false,
      status: 'available',
      linkedItem: 'GTC',
      groups: unchosen(groups).groups,
    );
    final done = find.widgetWithText(FilledButton, 'Done');
    bool ready(WidgetTester tester) => tester.widget<FilledButton>(done).enabled;

    for (final look in [phone, smallPhone, tabletSide]) {
      testWidgets('say what Done waits for, in view, and nothing moves as it is picked: ${look.name}', (tester) async {
        final t = await terminal(tester);
        sized(tester, look);
        await tester.pumpWidget(
          MaterialApp(
            theme: PosTheme.light(),
            home: opensBox((_) => DishChoicesSheet(api: t.api, option: asking(['spice', 'rice']))),
          ),
        );
        await openBox(tester);
        final box = theBox(tester);
        final waits = find.byKey(const ValueKey('dish-waits-for'));
        List<String> says() => [for (final it in tester.widgetList<Text>(waits)) it.data!];
        (Rect, Rect) stand() => (theBox(tester), tester.getRect(done));
        final first = stand();
        expect(says(), ['Choose spice level\nChoose rice']);
        expect(ready(tester), isFalse);
        expect(waits.hitTestable(), findsOneWidget);
        expect(box.expandToInclude(tester.getRect(waits)), box);
        for (final (choice, left) in [
          ('choice:spice:medium@0', ['Choose rice']),
          ('choice:rice:white@0', <String>[]),
        ]) {
          final tile = find.byKey(ValueKey(choice));
          await tester.ensureVisible(tile);
          await tester.pump();
          await tester.tap(tile);
          await tester.pump();
          expect(says(), left);
          expect(stand(), first, reason: '$choice was picked, and nothing moved');
        }
        expect(ready(tester), isTrue);
        await stop(tester);
      });
    }

    testWidgets('and of one that asks nothing keep no room for it', (tester) async {
      final t = await terminal(tester);
      sized(tester, phone);
      Future<double> tall(List<GroupDetail> groups) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: PosTheme.light(),
            home: opensBox(
              (_) => DishChoicesSheet(
                api: t.api,
                option: OptionDetail(
                  optionId: 'soup',
                  name: 'Miso soup',
                  price: '0.00',
                  isDefault: false,
                  status: 'available',
                  linkedItem: 'MISO',
                  groups: groups,
                ),
              ),
            ),
          ),
        );
        await openBox(tester);
        expect(ready(tester), isTrue);
        return tester.getRect(done).top - tester.getRect(find.byKey(const ValueKey('dish-note'))).bottom;
      }

      final none = await tall(const []);
      final groups = unchosen(const []).groups;
      expect(await tall([...groups.where((g) => !g.required)]), none);
      // (a dish it may come with asks for its rice, and comes with one: nothing can be missing there either)
      final answered = [...groups.where((g) => g.required && g.single)];
      expect(answered, isNotEmpty);
      final side = OptionDetail(
        optionId: 'side:gtc',
        name: "General Tso's Chicken",
        price: '0.00',
        isDefault: false,
        status: 'available',
        linkedItem: 'GTC',
        groups: answered,
      );
      expect(
        await tall([
          GroupDetail(groupId: 'side', name: 'Side', minSelect: 0, options: [side]),
        ]),
        none,
      );
      await stop(tester);
    });
  });

  // "No" on a side still asked which sauce the side was to have, and the dish could not be added without one.
  testWidgets('a dish left off as a choice asks nothing of its own', (tester) async {
    final t = await terminal(tester);
    final dish = ItemDetail.fromJson(part(part(golden(), 'dishes'), 'dish'));
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: opensBox((_) => ItemSheet(api: t.api, entry: gtc(), detail: dish)),
      ),
    );
    await openBox(tester);
    final wings = find.byKey(const ValueKey('choice:side:wings@0'));
    final spice = find.byKey(const ValueKey('inside:side:wings'));
    final changed = find.descendant(of: wings, matching: find.byIcon(Icons.tune)); // the mark of a dish made otherwise
    await tester.tap(wings);
    await rest(tester);
    await tester.tap(find.byKey(const ValueKey('choice:spice:medium@1')));
    await rest(tester);
    expect((spice.evaluate().length, changed.evaluate().length), (1, 1));
    await tester.tap(find.byKey(const ValueKey('instruction:no')));
    await tester.pump();
    await tester.tap(wings);
    await rest(tester);
    expect(find.descendant(of: wings, matching: find.text('No Chicken wings')), findsOneWidget);
    expect((spice.evaluate().length, changed.evaluate().length), (0, 0));
    // the word taken off again: the side is back, with its question and what was picked of it
    await tester.tap(find.byKey(const ValueKey('instruction:no')));
    await tester.pump();
    await tester.tap(wings);
    await rest(tester);
    expect((spice.evaluate().length, changed.evaluate().length), (1, 1));
    await stop(tester);
  });

  // The dish was read before its sheet came up, and again by the sheet; and a second tap in the meantime put a second
  // sheet over the first, which changed the line once more when both were done with.
  testWidgets('a dish of the check tapped twice opens once, and is read once', (tester) async {
    final near = Near();
    final t = await terminal(tester, near: near);
    t.hub.orders.add(
      table('o1', {
        'L1': {
          ...line("General Tso's Chicken (Quart)", course: '1'),
          'request': {
            'variant_id': 'GTC:quart',
            'entry_id': 'dinner:87',
            'selections': [
              {'group_id': 'rice', 'option_id': 'rice:brown'},
            ],
          },
          'priced': {'item': 'GTC', 'entry_id': 'dinner:87', 'variant_id': 'GTC:quart'},
        },
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1'),
      ),
    );
    await rest(tester);
    near
      ..asked.clear()
      ..took = (_) => const Duration(milliseconds: 500);
    final dish = find.textContaining("General Tso's Chicken (Quart)");
    await tester.tap(dish);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(dish);
    await tester.pump(const Duration(milliseconds: 400));
    await rest(tester);
    expect(find.byType(ItemSheet, skipOffstage: false), findsOneWidget);
    expect(near.asked.where((path) => path == '/menu/items/GTC'), hasLength(1));
    // and once it is closed the dish opens again
    await tester.tap(find.text('Cancel'));
    await rest(tester);
    expect(find.byType(ItemSheet), findsNothing);
    await tester.tap(dish);
    await tester.pump(const Duration(milliseconds: 600));
    await rest(tester);
    expect(find.byType(ItemSheet), findsOneWidget);
    await stop(tester);
    await tester.pump(const Duration(seconds: 3));
  });
}
