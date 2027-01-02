import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/screens/eighty_six_board.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/points_by_hand_dialog.dart';
import 'package:pos_app/screens/reading_column.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'every_look.dart';
import 'finding_hubs_test.dart' show HandFinder, addressBox, hub1, nameBox;
import 'hub.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// The look faults the sweep of every screen found and left (audit of 2026-12-24, third batch): a dish's
/// name squeezed beside its button on the board of what is sold out, three lines of help cut with dots in a
/// terminal's Settings, two lists stretched across a wide window, Points by hand drawn as a hub that did
/// not answer, and its empty list headed by a line. Each is measured here where it showed, and on an
/// ordinary phone, where nothing is to move.
///
/// The words are measured in the letters a device draws them in: a test's own letters are squares, wider
/// than a device's, and whether a line of help is whole on a phone depends on how wide its letters are.

/// An ordinary phone with large type, and the smallest phone with type of the usual size: the board's button
/// stands beside a dish's name on both, and under it on the smallest phone with large type ([smallPhone]).
const phoneLarge = (name: 'phone with large type', size: Size(390, 844), type: 1.3);
const smallUsual = (name: 'small phone', size: Size(320, 568), type: 1.0);
const phoneSide = (name: 'phone on its side', size: Size(844, 390), type: 1.0);
const smallSide = (name: 'small phone on its side with large type', size: Size(568, 320), type: 1.3);

Finder key(String name) => find.byKey(ValueKey(name));

Scene named(String name) => scenes.singleWhere((scene) => scene.name == name);

/// The device [look] is, set after whatever a helper set.
void device(WidgetTester tester, Look look) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = look.size;
  tester.platformDispatcher.textScaleFactorTestValue = look.type;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The words on the screen that hold [part], as they are laid out.
RenderParagraph words(WidgetTester tester, String part) =>
    tester.renderObject<RenderParagraph>(find.textContaining(part).first);

/// How tall [paragraph]'s words are at the width they have with nothing to cut them short. What stands among them and
/// is no word (the arrow between a sum and the cent made of it) has the room that it has there.
double tallWhole(RenderParagraph paragraph) {
  final among = <PlaceholderSpan>[];
  paragraph.text.visitChildren((span) {
    if (span is PlaceholderSpan) among.add(span);
    return true;
  });
  final rooms = <Size>[];
  paragraph.visitChildren((child) => rooms.add((child as RenderBox).size));
  final painter =
      TextPainter(text: paragraph.text, textDirection: paragraph.textDirection, textScaler: paragraph.textScaler)
        ..setPlaceholderDimensions([
          for (final (n, span) in among.indexed)
            PlaceholderDimensions(size: rooms[n], alignment: span.alignment, baseline: span.baseline),
        ])
        ..layout(maxWidth: paragraph.size.width);
  final tall = painter.height;
  painter.dispose();
  return tall;
}

/// Every word of [paragraph] is drawn: none is cut with dots, and none is under its edge.
bool whole(RenderParagraph paragraph) =>
    !paragraph.didExceedMaxLines && tallWhole(paragraph) <= paragraph.size.height + 0.5;

/// The widest word of [paragraph], on a line of its own.
double widestWord(RenderParagraph paragraph) {
  var widest = 0.0;
  for (final word in paragraph.text.toPlainText().split(RegExp(r'\s+'))) {
    final painter = TextPainter(
      text: TextSpan(text: word, style: paragraph.text.style),
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
    )..layout();
    if (painter.width > widest) widest = painter.width;
    painter.dispose();
  }
  return widest;
}

/// Where a row of the board stands: the row, the dish's name, the line under it and its button.
typedef BoardRowAt = ({Rect row, Rect name, Rect said, Rect button, double widest});

BoardRowAt boardRow(WidgetTester tester, String id, String name) {
  final paragraph = words(tester, name);
  return (
    row: tester.getRect(key('board:$id')),
    name: tester.getRect(find.textContaining(name).first),
    said: tester.getRect(key('board-said:$id')),
    button: tester.getRect(key('board-back:$id')),
    widest: widestWord(paragraph),
  );
}

/// The board of the sweep (a dish of eighty letters, two short ones), drawn at [look].
Future<Map<String, BoardRowAt>> boardAt(WidgetTester tester, Look look) async {
  final rows = <String, BoardRowAt>{};
  final reported = await draw(
    tester,
    named('the sold-out board'),
    PosTheme.light(),
    look,
    drawn: () async {
      rows['long'] = boardRow(tester, 'LONG:quart', 'Crispy Aromatic');
      rows['wings'] = boardRow(tester, 'WINGS:6pc', 'Chicken wings');
      rows['roll'] = boardRow(tester, 'EGGROLL:regular', 'Egg roll');
    },
  );
  expect(reported, isEmpty);
  return rows;
}

/// A terminal's Settings on [look]: one that is being set up, on a device that calls itself [ownName],
/// where [settings] is not given.
Future<HandFinder> settingsAt(WidgetTester tester, Look look, {Settings? settings, String ownName = ''}) async {
  final finder = HandFinder();
  final kept = settings ?? Settings(device: '', endpoints: const []);
  device(tester, look);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: SettingsScreen(
        settings: kept,
        firstRun: !kept.isConfigured,
        finder: finder,
        ownName: ownName,
        namesAt: (base) async => ['bar1', ownName],
      ),
    ),
  );
  await tester.pump();
  return finder;
}

/// Where the first rows of the Settings stand: the two boxes of a terminal and the card under them.
Map<String, Rect> settingsPlaces(WidgetTester tester) => {
  'name': tester.getRect(find.byKey(nameBox)),
  'addresses': tester.getRect(find.byKey(addressBox)),
  'the next card': tester.getRect(key('terminal:print-relay')),
};

/// The same wherever the page was scrolled to: how big the two boxes are, and how far under the first the
/// second and the next card stand.
Map<String, Object> settingsShape(WidgetTester tester) {
  final at = settingsPlaces(tester);
  return {
    'name': at['name']!.size,
    'addresses': at['addresses']!.size,
    'addresses under the name': at['addresses']!.top - at['name']!.top,
    'the next card under the name': at['the next card']!.top - at['name']!.top,
  };
}

const nameHelp = 'Letters and digits, unique per terminal';
const addressHelp = 'then the standby hub, then the cloud';

void main() {
  setUpAll(deviceLetters);

  group('The board of what is sold out, where a row is too narrow for a name beside its button', () {
    testWidgets('on a small phone with large type the button stands under the dish, at the row\'s end', (tester) async {
      final rows = await boardAt(tester, smallPhone);
      for (final MapEntry(key: dish, value: at) in rows.entries) {
        expect(at.name.width, closeTo(at.row.width, 0.5), reason: '$dish: its name has the whole row');
        expect(at.said.width, closeTo(at.row.width, 0.5), reason: '$dish: and so has the line under it');
        expect(at.button.top, greaterThanOrEqualTo(at.said.bottom), reason: '$dish: the button is under both');
        expect(at.button.right, closeTo(at.row.right, 0.5), reason: '$dish: at the row\'s end');
        expect(at.button.bottom, lessThanOrEqualTo(at.row.bottom), reason: '$dish: and inside its row');
        expect(at.button.height, greaterThanOrEqualTo(44), reason: '$dish: a whole thing to touch');
      }
    });

    testWidgets('no word of a long dish is broken there, and none on the smallest phone with usual type', (
      tester,
    ) async {
      for (final look in [smallPhone, smallUsual]) {
        final long = (await boardAt(tester, look))['long']!;
        // (it was 70 across for a word of 101, and "Aromatic" went on as "Aromati / c")
        expect(long.widest, lessThanOrEqualTo(long.name.width), reason: look.name);
      }
    });

    testWidgets('how much room the button needs beside a name goes by the size of the type', (tester) async {
      // 320 across: beside in type of the usual size, under in large type, where the same row is too
      // narrow for a name of large letters beside a button of large letters
      final usual = (await boardAt(tester, smallUsual))['long']!;
      expect(usual.button.left, greaterThanOrEqualTo(usual.name.right));
      expect(usual.widest, lessThanOrEqualTo(usual.name.width));
      final large = (await boardAt(tester, smallPhone))['long']!;
      expect(large.button.top, greaterThanOrEqualTo(large.said.bottom));
      expect(large.name.width, closeTo(large.row.width, 0.5));
    });

    testWidgets('on a phone the button stands beside the name', (tester) async {
      // (the name had 151 of the row and 140 in large type, and a line more, until every box of a phone stood 16
      // from each side of it: box_shape_test.dart)
      for (final (look, tall, wide) in [(phone, 112.0, 198.8), (phoneLarge, 167.0, 188.3)]) {
        final long = (await boardAt(tester, look))['long']!;
        expect(long.button.left, greaterThanOrEqualTo(long.name.right), reason: look.name);
        expect(long.button.center.dy, closeTo(long.row.center.dy, 0.5), reason: look.name);
        expect(long.button.right, closeTo(long.row.right, 0.5), reason: look.name);
        expect(long.row.height, tall, reason: look.name);
        expect(long.name.width, closeTo(wide, 0.1), reason: look.name);
        expect(long.widest, lessThanOrEqualTo(long.name.width), reason: look.name);
      }
    });

    testWidgets('a dish that cannot be brought back says so on its row, and nothing moves', (tester) async {
      final t = await terminal(tester);
      t.hub.board = [
        {'target_id': 'D:1', 'name': longDish, 'status': 'sold_out', 'by': 'Mike'},
        {'target_id': 'D:2', 'name': 'Lobster', 'status': 'available', 'left': 3, 'total': 8},
      ];
      device(tester, smallPhone);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: EightySixBoard(api: t.api, by: 'Mike'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Map<String, Rect> places() => {
        for (final name in ['board:D:1', 'board:D:2', 'board-back:D:1', 'board-back:D:2', 'board-said:D:2'])
          name: tester.getRect(key(name)),
        'box': tester.getRect(find.byType(AlertDialog)),
      };
      final before = places();
      expect(before['board-back:D:2']!.top, greaterThanOrEqualTo(before['board-said:D:2']!.bottom));
      t.hub.down = true;
      await tester.tap(key('board-back:D:2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Text>(key('board-said:D:2')).data, 'The hub is not answering');
      expect(places(), before);
      await stop(tester);
    });
  });

  group('What a screen shows while nobody is signed in, four buttons in its Settings', () {
    // (they read "PO…", "Pi…", "Gu…" and "Ki…" on an iPhone: each word had 24 beside its icon)
    const four = ['POS pad', 'Pickup', 'Guest', 'Kitchen'];
    final buttons = key('standby-role-selector');
    Finder said(String word) => find.descendant(of: buttons, matching: find.text(word));

    for (final (look, rows, icons) in [
      (phone, 1, false),
      (phoneLarge, 2, true),
      (smallUsual, 2, true),
      (smallPhone, 2, false),
      (tabletUp, 1, true),
      (macWide, 1, true),
    ]) {
      testWidgets('every word is whole, whichever is picked, and none goes to another row: ${look.name}', (
        tester,
      ) async {
        await settingsAt(tester, look);
        await tester.ensureVisible(buttons);
        await tester.pumpAndSettle();
        List<double> tops() => [for (final word in four) tester.getCenter(said(word)).dy];
        final before = tops(), room = tester.getRect(buttons);
        expect(before.toSet(), hasLength(rows));
        expect(find.descendant(of: buttons, matching: find.byType(Icon)), icons ? findsNWidgets(4) : findsNothing);
        for (final picked in four) {
          await tester.tap(said(picked));
          await tester.pumpAndSettle();
          for (final word in four) {
            final paragraph = tester.renderObject<RenderParagraph>(said(word));
            expect(whole(paragraph), isTrue, reason: '"$word" with $picked picked');
            expect(paragraph.size.height, lessThan(30), reason: 'on one line');
          }
          expect(tops(), before, reason: '$picked picked');
          expect(tester.getRect(buttons), room, reason: '$picked picked');
        }
      });
    }
  });

  group('A terminal\'s Settings on a phone', () {
    for (final look in [phone, smallPhone, macNarrow]) {
      testWidgets('the help under both boxes and the name of the second are whole: ${look.name}', (tester) async {
        await settingsAt(tester, look);
        for (final part in [nameHelp, addressHelp, 'Hub addresses']) {
          expect(whole(words(tester, part)), isTrue, reason: '"$part…" is cut short');
        }
        // what the name of the box said after its first two words is said under the box
        expect(find.textContaining('ne per line'), findsOneWidget);
        expect(find.textContaining('in failover order'), findsOneWidget);
        expect(find.textContaining('unique per terminal, e.g. bar1 or ipad3'), findsOneWidget);
        // (the example is whole and on one line: no line ends inside it)
        final example = words(tester, '10.27.1.81:8000');
        expect(example.text.toPlainText(), endsWith('e.g. http://\u206010.27.1.81:8000'));
        final ends = example.getBoxesForSelection(
          TextSelection(
            baseOffset: example.text.toPlainText().indexOf('http://'),
            extentOffset: example.text.toPlainText().length,
          ),
        );
        expect(ends.map((box) => box.top).toSet(), hasLength(1), reason: 'the address stands on one line');
      });
    }

    // A device's name of four letters makes the hub's note a line shorter than the help it takes the
    // place of, and one of forty makes it a line longer: neither moves anything.
    for (final own in ['iPad', 'Michaels-MacBook-Pro-in-the-back-office']) {
      for (final look in [phone, smallPhone]) {
        testWidgets('the hub\'s note comes under the name and goes, and nothing moves: $own, ${look.name}', (
          tester,
        ) async {
          final finder = await settingsAt(tester, look, ownName: own);
          final before = settingsPlaces(tester);
          expect(find.textContaining(nameHelp), findsOneWidget);

          finder.search.value = const HubsFound(hubs: [hub1]);
          await tester.pump(); // the hub's answer
          await tester.pump();
          final note = 'The hub already has a screen named $own';
          expect(find.text(note), findsOneWidget);
          expect(find.textContaining(nameHelp), findsNothing);
          expect(whole(words(tester, note)), isTrue);
          expect(settingsPlaces(tester), before, reason: 'the note came');

          // typed over, the box is the person's and the line says its usual words again
          await tester.enterText(find.byKey(nameBox), 'bar2');
          await tester.pump();
          expect(find.text(note), findsNothing);
          expect(find.textContaining(nameHelp), findsOneWidget);
          expect(settingsPlaces(tester), before, reason: 'the note went');
        });
      }
    }

    for (final look in [phone, smallPhone]) {
      testWidgets('what is wrong with an address is said in the room its help has: ${look.name}', (tester) async {
        await settingsAt(
          tester,
          look,
          settings: Settings(device: 't1', endpoints: const ['http://hub:8000']),
        );
        final before = settingsPlaces(tester);
        final shape = settingsShape(tester);

        // a line that is no address: few words, in the room of the help
        await tester.enterText(find.byKey(addressBox), 'http://hub:8000\nhttp://192.168.1.10:8OOO');
        await tester.pumpAndSettle();
        expect(find.text('Line 2 is not an address'), findsOneWidget);
        expect(find.textContaining(addressHelp), findsNothing);
        expect(settingsPlaces(tester), before, reason: 'the words came');

        // an address the app will send nothing to: a sentence that names it, and whole
        await tester.enterText(find.byKey(addressBox), 'http://hub:8000\nhttp://orders.example.com:8000');
        await tester.pumpAndSettle();
        expect(whole(words(tester, 'Not used: orders.example.com')), isTrue);
        // (on a phone it is as long as the help; on the smallest with large type it is a line longer, and
        // that line moves what is under the box: the sentence is as long as what was typed)
        if (look == phone) expect(settingsPlaces(tester), before, reason: 'a longer sentence came');

        await tester.enterText(find.byKey(addressBox), 'http://hub:8000\nhttp://192.168.1.10:8000');
        await tester.pumpAndSettle();
        expect(find.textContaining(addressHelp), findsOneWidget);
        expect(settingsShape(tester), shape, reason: 'the words went');
      });
    }

    testWidgets('on a tablet the help is a line under each box, as it was', (tester) async {
      await settingsAt(
        tester,
        tabletSide,
        settings: Settings(device: 't1', endpoints: const ['http://hub:8000']),
      );
      // as it was measured before this part: nothing on a wide screen moved (but by the 2 that the inside of this card
      // came nearer to its sides, to stand under the others')
      expect(tester.getSize(find.byKey(nameBox)), const Size(828, 68));
      expect(tester.getSize(find.byKey(addressBox)), const Size(828, 116));
      expect(tester.getRect(key('terminal:print-relay')).top, 488);
      for (final part in [nameHelp, addressHelp]) {
        final help = words(tester, part);
        expect(help.size.height, tallWhole(words(tester, nameHelp)), reason: 'one line');
        expect(whole(help), isTrue);
      }
    });
  });

  group('A list on a wide screen keeps to the reading column', () {
    for (final (scene, list) in [('orders ahead', 'ahead-list'), ('online orders', 'online-list')]) {
      for (final look in [tabletSide, macWide, tabletUp]) {
        testWidgets('$scene: ${look.name}', (tester) async {
          late Rect at;
          late Rect card;
          var columns = 0;
          final reported = await draw(
            tester,
            named(scene),
            PosTheme.light(),
            look,
            drawn: () async {
              at = tester.getRect(key(list));
              card = tester.getRect(find.descendant(of: key(list), matching: find.byType(Card)).first);
              columns = find.ancestor(of: key(list), matching: find.byType(ReadingColumn)).evaluate().length;
            },
          );
          expect(reported, isEmpty);
          expect(columns, 1, reason: 'the column the notes, the log and the contests keep to');
          expect(at.width, ReadingColumn.atMost, reason: 'as wide as one column of a report');
          expect(at.center.dx, look.size.width / 2, reason: 'in the middle of the screen');
          expect(card.width, lessThanOrEqualTo(ReadingColumn.atMost));
        });
      }

      testWidgets('$scene on a phone has the whole width, as it had', (tester) async {
        for (final look in [phone, smallPhone, macNarrow]) {
          late Rect at;
          late Rect card;
          final reported = await draw(
            tester,
            named(scene),
            PosTheme.light(),
            look,
            drawn: () async {
              at = tester.getRect(key(list));
              card = tester.getRect(find.descendant(of: key(list), matching: find.byType(Card)).first);
            },
          );
          expect(reported, isEmpty);
          expect((at.left, at.width), (0, look.size.width), reason: look.name);
          expect((card.left, card.right), (12, look.size.width - 12), reason: look.name);
        }
      });
    }
  });

  group('What stands in the cards of Settings and of Location', () {
    setUpAll(deviceLetters);

    /// The name of every card and every row of a card that begins with a sign, on [scene] drawn as tall as it is: what it
    /// says, where it begins and in what letters, and where its sign begins and in what color.
    Future<List<({String says, double left, double sign, Color? color, String letters})>> heads(
      WidgetTester tester,
      String scene,
    ) async {
      final found = <({String says, double left, double sign, Color? color, String letters})>[];
      final trouble = await draw(
        tester,
        named(scene),
        PosTheme.light(),
        (name: 'as tall as the page', size: const Size(390, 14000), type: 1.0),
        drawn: () async {
          final all = tester.renderObjectList<RenderParagraph>(find.byType(RichText)).toList();
          double left(RenderParagraph it) => it.localToGlobal(Offset.zero).dx;
          for (final (n, sign) in all.indexed) {
            final code = sign.text.toPlainText().runes.first;
            // (a chip's sign, a bin and an arrow stand further in, the page's own arrow back higher up; a handle is held)
            final row = code >= 0xE000 && sign.size.height == 24 && left(sign) < 45;
            final held = code == Icons.drag_handle.codePoint;
            if (!row || held || sign.localToGlobal(Offset.zero).dy < 130) continue;
            final name = all[n + 1]; // (the name of a row or of a card comes right after its sign)
            found.add((
              says: name.text.toPlainText(),
              left: left(name),
              sign: left(sign),
              color: sign.text.style?.color,
              letters: '${name.text.style?.fontSize} ${name.text.style?.fontWeight?.value}',
            ));
          }
        },
      );
      expect(trouble, isEmpty);
      return found;
    }

    // (three cards of Settings kept 16, 18 and 20 from their side, and the signs of five rows were grey)
    for (final (name, side) in [('Settings, everything on', 38.0), ('Location, everything set up', 34.0)]) {
      testWidgets('$name: the signs stand under each other, and so do the names beside them', (tester) async {
        final all = await heads(tester, name);
        expect(all.length, greaterThan(14));
        expect([
          for (final it in all)
            if (it.sign != side || it.left != side + 40) '${it.says}: ${it.sign}, ${it.left}',
        ], isEmpty);
      });

      // (the name over buttons to pick from was written fatter than that of the switch beside it)
      testWidgets('$name: every sign has the one color, and every name is written the same way', (tester) async {
        final accent = PosTheme.light().colorScheme.primary;
        expect([
          for (final it in await heads(tester, name))
            if (it.color != accent || it.letters != '16.0 400')
              '${it.says}: ${it.color == accent ? '' : 'grey, '}${it.letters}',
        ], isEmpty);
      });
    }

    testWidgets('the two cards of Performance are one group, as the cards of every other part are', (tester) async {
      final found = <double>[];
      expect(
        await draw(
          tester,
          named('Settings, everything on'),
          PosTheme.light(),
          (name: 'as tall as the page', size: const Size(390, 14000), type: 1.0),
          drawn: () async {
            Rect card(String name) =>
                tester.getRect(find.ancestor(of: key(name), matching: find.byType(AnimatedContainer)).first);
            found.add(card('terminal:mishaps').top - card('terminal:smoothness').bottom);
          },
        ),
        isEmpty,
      );
      expect(found, [3]);
    });
  });

  group('The card of a printer', () {
    for (final look in const [
      (name: 'phone', size: Size(390, 6000), type: 1.0),
      (name: 'small phone with large type', size: Size(320, 6000), type: 1.3),
    ]) {
      testWidgets('has the same room at both its sides, and what stands in a row of it stands apart: ${look.name}', (
        tester,
      ) async {
        final wrong = <String>[];
        final reported = await draw(
          tester,
          named('Printers'),
          PosTheme.light(),
          look,
          drawn: () async {
            for (final id in ['line', 'sushi', 'bar', 'door']) {
              final card = tester.getRect(key('printer:$id'));
              final title = tester.getRect(key('printer-title:$id'));
              final side = title.left - card.left;
              for (final said in find.descendant(of: key('printer:$id'), matching: find.byType(RichText)).evaluate()) {
                final words = (said.widget as RichText).text.toPlainText();
                if (words.runes.length == 1) continue; // a sign
                final over = side - (card.right - tester.getRect(find.byWidget(said.widget)).right);
                if (over > 0.5) wrong.add('$id: "$words" ends ${over.round()} further out than the title begins');
              }
              final add = tester.getRect(key('printer-station-add:$id'));
              if (add.height < 44) wrong.add('$id: a finger has ${add.height.round()} to pick a station by');
              if (id == 'line') {
                final gap = tester.getRect(find.text('first')).left - title.right;
                if (gap < 8) wrong.add('"first" stands ${gap.round()} from the title');
              }
            }
            // The printers that step in, one under the other: a name of three lines does not run into the next.
            final one = tester.getRect(find.textContaining('10.27.1.23').hitTestable().first);
            final next = tester.getRect(find.textContaining('10.27.1.44').hitTestable().first);
            if (next.top - one.bottom < 8) wrong.add('two that step in stand ${(next.top - one.bottom).round()} apart');
          },
        );
        expect(reported, isEmpty);
        expect(wrong, isEmpty, reason: wrong.join('\n'));
      });
    }
  });

  testWidgets('what was struck out in the log ends where the lines between the entries end', (tester) async {
    late Rect card, said;
    final reported = await draw(
      tester,
      named("the manager's log"),
      PosTheme.light(),
      phone,
      drawn: () async {
        card = tester.getRect(key('log-card:2026-11-16'));
        said = tester.getRect(find.textContaining('left her umbrella'));
      },
    );
    expect(reported, isEmpty);
    expect(card.right - said.right, greaterThanOrEqualTo(said.left - card.left));
  });

  group('Points by hand', () {
    Future<Terminal> pump(
      WidgetTester tester,
      Look look, {
      List<Map<String, dynamic>>? changes,
      bool away = false,
    }) async {
      final t = await terminal(tester);
      t.hub
        ..handChanges = changes
        ..down = away;
      device(tester, look);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: PointsByHandScreen(api: t.api, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('on a hub too old for it: the sign of an update, and no Try again that cannot help', (tester) async {
      final t = await pump(tester, phone);
      final said = tester.widget<NotRead>(find.byType(NotRead));
      expect(said.words, 'This hub is older than points by hand. Update the hub to see them here.');
      expect(said.older, isTrue);
      expect(find.byIcon(Icons.system_update_alt), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsNothing, reason: 'the hub answered: it is not away');
      expect(find.text('Try again'), findsNothing);

      // the bar's button still reads again: the hub may have been updated since
      t.hub.handChanges = [];
      await tester.tap(key('hand-list-refresh'));
      await tester.pumpAndSettle();
      expect(find.byType(NotRead), findsNothing);
      expect(find.text('Nobody gave or took points by hand in the last 12 months.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub that is away or refuses still has the cloud and Try again', (tester) async {
      final t = await pump(tester, phone, changes: [], away: true);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.widget<NotRead>(find.byType(NotRead)).older, isFalse);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // and after a hub too old, one that is away is said as one that is away
      t.hub
        ..down = false
        ..handChanges = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(tester.widget<NotRead>(find.byType(NotRead)).older, isTrue);
      t.hub.down = true;
      await tester.tap(key('hand-list-refresh'));
      await tester.pumpAndSettle();
      expect(tester.widget<NotRead>(find.byType(NotRead)).older, isFalse);
      expect(find.text('Try again'), findsOneWidget);
      await stop(tester);
    });

    for (final look in [phone, tabletSide]) {
      testWidgets('with nothing in it, it says so in its middle: ${look.name}', (tester) async {
        await pump(tester, look, changes: []);
        final middle = tester.widget<MiddleWords>(find.byType(MiddleWords));
        expect(middle.words, 'Nobody gave or took points by hand in the last 12 months.');
        expect(middle.icon, Icons.edit_note, reason: 'the sign of the button that opens this list');
        final at = tester.getRect(find.text(middle.words));
        final body = Rect.fromLTRB(0, kToolbarHeight, look.size.width, look.size.height);
        expect(at.center.dx, closeTo(body.center.dx, 0.5));
        expect((at.center.dy - body.center.dy).abs(), lessThan(40), reason: 'in the middle, not at the top');
        expect(key('hand-list'), findsNothing, reason: 'no list of one heading');
        await stop(tester);
      });
    }
  });
}
