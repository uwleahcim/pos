import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart' show boxes;
import 'every_look.dart';
import 'guest_display_test.dart' show rulesKept;
import 'how_much_fits_test.dart' show category, menuOf, pumpMenu;
import 'look_leftovers_test.dart' show device, tallWhole, whole, words;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'words_whole_test.dart' show notWhole;

/// The smallest phone with large type, as tall as the page on it: a list builds only what it shows.
const _smallTall = (name: 'the smallest phone with large type, down the page', size: Size(320, 6000), type: 1.3);

/// Words that tell somebody what to do are whole (docs/how-much-fits.md, "Help is never cut"): the line of help
/// under a field, what a search box says it looks for, and what a kind of row is for. Measured in the letters a
/// device draws them in, on the devices where each was cut.
void main() {
  setUpAll(deviceLetters);

  /// The words that hold [part] in [scene] on [look], and whether every one of them is drawn.
  Future<bool> read(WidgetTester tester, Scene scene, Look look, String part) async {
    late bool all;
    final reported = await draw(
      tester,
      scene,
      PosTheme.light(),
      look,
      drawn: () async => all = whole(words(tester, part)),
    );
    expect(reported, isEmpty, reason: '${scene.name}, ${look.name}');
    return all;
  }

  Scene named(String name) => [...scenes, ...boxes].singleWhere((scene) => scene.name == name);

  test('how many lines the words under a field may take is said once, in the theme', () {
    final said = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && RegExp('(helper|error)MaxLines:').hasMatch(file.readAsStringSync()))
          file.path.replaceAll(r'\', '/'),
    ];
    expect(said, ['lib/screens/theme.dart']);
  });

  // A name with nothing said about its end goes on in a second line, and the closed box shows the first alone: "Dinner
  // › Chef's" for "Dinner › Chef's specials", as if that were all of it.
  test('every name in a list that is picked from is one line, cut with dots where it is too long', () {
    final without = <String>[];
    var names = 0;
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final item in RegExp(r'DropdownMenuItem(<[^>]*>)?\(').allMatches(source)) {
        var end = item.end;
        for (var open = 1; open > 0; end++) {
          open += switch (source[end]) {
            '(' => 1,
            ')' => -1,
            _ => 0,
          };
        }
        names++;
        final said = source.substring(item.start, end);
        if (!said.contains('overflow: TextOverflow.ellipsis')) without.add('${file.path}: $said');
      }
    }
    expect(names, greaterThan(20));
    expect(without, isEmpty);
  });

  testWidgets('a section longer than its box says that its name goes on', (tester) async {
    late RenderParagraph section;
    late bool dots, hidden;
    final reported = await draw(
      tester,
      named('a new dish'),
      PosTheme.light(),
      smallPhone,
      drawn: () async {
        section = words(tester, "Dinner › Chef's specials");
        dots = section.didExceedMaxLines;
        hidden = !dots && tallWhole(section) > section.size.height + 0.5;
      },
    );
    expect(reported, isEmpty);
    expect((dots, hidden), (true, false));
  });

  testWidgets('the words under a field are whole however narrow the box and however large the type', (tester) async {
    const help =
        "The name you gave the tunnel's route at Cloudflare, the same one GloriaFood's pushes use. "
        'Leave it empty to try the push door alone';
    device(tester, smallPhone);
    final heights = <double>{};
    // (the same words in the colour of a mistake take the same room: nothing under the field moves)
    for (final decoration in const [
      InputDecoration(labelText: 'The address', helperText: help),
      InputDecoration(labelText: 'The address', helperText: help, errorText: help),
      InputDecoration(labelText: 'The address', errorText: help),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(40),
              child: TextField(decoration: decoration),
            ),
          ),
        ),
      );
      expect(whole(words(tester, help)), isTrue);
      heights.add(tester.getSize(find.byType(TextField)).height);
    }
    expect(heights, hasLength(1));
  });

  for (final (scene, part, looks) in [
    ('the texts', 'Name, number or word', [phone, tabletUp, tabletSide, macWide]),
    ('a layout drawn from a real ticket', 'Table, order, guest or dish', [phone, tabletUp]),
    ("a kind of ticket's own layout", 'Sushi ticket, Rush ticket…', [phone, tabletUp]),
    ('something added to a layout', 'Group fields or rows inside', [phone, smallPhone]),
    ('something added to a layout', 'side by side with resizable columns', [phone, smallPhone]),
    ('another GloriaFood account', "In that account's GloriaFood admin", [phone, smallPhone]),
    ('another GloriaFood account', 'Yours to choose.', [phone, smallPhone]),
    // (behind a name of forty letters the size of the party was cut off)
    ('a booked table tapped', 'party of 12', [phone, smallPhone, tabletUp]),
    // (three buttons side by side: the last of them read "One che…")
    ('a check split', 'One check', [phone, smallPhone]),
    // (when it came was cut off: "Something the website sent · Nov 2…")
    ('online orders', 'Something the website sent', [_smallTall]),
  ]) {
    testWidgets('$scene: "$part"', (tester) async {
      for (final look in looks) {
        expect(await read(tester, named(scene), look, part), isTrue, reason: look.name);
      }
    });
  }

  // "Combinatio" and "n Plates", on the menu's first page: a tile among categories alone, one that is open, and one
  // that is as tall as a dish's because dishes stand beside it.
  testWidgets('no word of what a category is called is broken on the smallest phone with large type', (tester) async {
    await pumpMenu(
      tester,
      menuOf([
        category('a', 'Combination Plates', dishes: 1),
        category('b', 'Vegetarian Selections', dishes: 2, holds: [category('c', 'Combination Plates', dishes: 12)]),
      ]),
      size: smallPhone.size,
      type: smallPhone.type,
    );
    expect(find.text('Combination Plates'), findsOneWidget);
    expect(notWhole(tester), isEmpty);
    await tester.tap(find.text('Vegetarian Selections'));
    await tester.pumpAndSettle();
    expect(find.text('Combination Plates'), findsNWidgets(2));
    expect(notWhole(tester), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  // Set, its label stands on the edge of the box; with nothing typed it stood in the box, twice as large.
  for (final under in ['10.00', '']) {
    testWidgets('what the small checks of a guest display are is whole, ${under.isEmpty ? 'none' : 'some'} set', (
      tester,
    ) async {
      for (final look in const [_smallTall, (name: 'a phone with large type', size: Size(390, 6000), type: 1.3)]) {
        final scene = named('the guest display set up')
            .filled((hub) => hub.guestDisplayRules = rulesKept(under: under));
        expect(await read(tester, scene, look, 'on a check under'), isTrue, reason: look.name);
      }
    });
  }

  testWidgets('the box that raises every price is whole in a Mac window: nothing in it scrolls', (tester) async {
    late double more;
    final reported = await draw(
      tester,
      named('prices raised'),
      PosTheme.light(),
      macWide,
      drawn: () async {
        final list = find.descendant(of: find.byKey(const ValueKey('raise-scroll')), matching: find.byType(Scrollable));
        more = tester.state<ScrollableState>(list.first).position.maxScrollExtent;
      },
    );
    expect(reported, isEmpty);
    expect(more, 0);
  });
}
