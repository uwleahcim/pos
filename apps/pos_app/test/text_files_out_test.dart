import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/text_pictures.dart';
import 'package:pos_app/texts.dart';

import 'hub.dart';
import 'text_pictures_test.dart' show Chooser, picture, picturesOn;
import 'texts_test.dart' show key, lee, pat, pumpTexts, tapKey, twoConversations;

/// Files in the staff's texts (docs/text-inbox.md, "Files the staff send"). The owner, 2026-12-13: "For
/// texting, expand attachments to support most common attachment types like pdf, excel."
///
/// - The button beside the box is for pictures and files where the hub knows of files; a phone or a tablet
///   is asked which, a Mac opens its file chooser.
/// - A file a text carries (a small PDF, a contact) goes in the text. Any other (a spreadsheet, a Word
///   file, a heavy PDF) goes as a link at the end of the words, and its tile says so before the text goes.
/// - The hub decides and makes the link; these tests are about the screens and what the hub is handed.

/// A hub that sends files, and can be reached from the internet.
void filesOn(Hub hub) {
  twoConversations(hub);
  hub.textSend = {...Hub.sendsFiles};
}

/// What the person at the screen chooses in the device's file chooser, one answer for each time it is
/// opened, and the most bytes each asking said a file may weigh.
class Files {
  Files(this.answers);

  final List<List<PickedFile>> answers;
  final asked = <int>[];

  Future<List<PickedFile>> call(int most) async {
    asked.add(most);
    return answers.removeAt(0);
  }
}

/// A file called [name] of [size] bytes, each of them [fill].
PickedFile file(String name, {int size = 2000, int fill = 7}) =>
    PickedFile(name, size, Uint8List.fromList(List.filled(size, fill)));

/// What the line under a chosen file's name says.
String way(WidgetTester tester, int n) => tester.widget<Text>(key('text-picked-way:$n')).data!;

/// Opens the sheet of the button and chooses a file.
Future<void> chooseFile(WidgetTester tester) async {
  await tapKey(tester, 'text-attach');
  await tapKey(tester, 'text-attach-file');
}

void main() {
  group('the words', () {
    test("a file's ending is read small, and a picture is known by it", () {
      expect(fileEnding('Prices.XLSX'), 'xlsx');
      expect(fileEnding('menu.final.pdf'), 'pdf');
      expect(fileEnding('README'), '');
      expect(fileEnding('.hidden'), '');
      expect(fileEnding('ends.'), '');
      expect(fileEnding('odd.na me'), '');
      expect(namedAPicture('IMG_0142.HEIC'), isTrue);
      expect(namedAPicture('dish.jpeg'), isTrue);
      expect(namedAPicture('menu.pdf'), isFalse);
    });

    test('how much a file weighs is said the way a person reads it', () {
      expect(sizeWords(1), '1 byte');
      expect(sizeWords(812), '812 bytes');
      expect(sizeWords(248400), '248 KB');
      expect(sizeWords(1240000), '1.2 MB');
      expect(sizeWords(12600000), '13 MB');
    });

    test('what the hub says of files is read, and a hub from before files says nothing of them', () {
      final before = TextSends.fromJson({'pictures': true, 'most': 5, 'bytes': 4500000});
      expect((before.known, before.filesKnown, before.files), (true, false, false));
      final said = TextSends.fromJson(Hub.sendsFiles);
      expect((said.filesKnown, said.files, said.fileBytes, said.linkDays), (true, true, 600000, 30));
      expect(said.carried, containsAll(['pdf', 'vcf', 'csv']));
      expect(said.carried, isNot(contains('xlsx')));
      final unreached = TextSends.fromJson({...Hub.sendsFiles, 'pictures': false, 'files': false});
      expect((unreached.filesKnown, unreached.files), (true, false));
    });

    test('a file goes in the text where its kind is carried and the files fit together, else as a link', () {
      final said = TextSends.fromJson(Hub.sendsFiles);
      List<bool> links(List<TextAttachment> attached) =>
          goAsLinks(attached, carried: said.carried, fileBytes: said.fileBytes);
      TextAttachment of(String name, int size) => TextAttachment.file(name, Uint8List(size));
      expect(links([of('Menu.pdf', 200000), of('Prices.xlsx', 9000), of('Dana.VCF', 400)]), [false, true, false]);
      // two PDFs that are too much together: the first goes in the text, the second as a link
      expect(links([of('a.pdf', 400000), of('b.pdf', 300000), of('c.pdf', 150000)]), [false, true, false]);
      expect(links([of('Heavy.pdf', 700000)]), [true]);
      // a picture is no file: it is never a link, and takes none of the files' room
      expect(links([TextAttachment.picture(Uint8List(900000)), of('Menu.pdf', 500000)]), [false, false]);
      expect(links([of('notes.txt', 100), of('Letter.docx', 100), of('Deck.pptx', 100)]), [true, true, true]);
    });

    test('what came of choosing files is said in one line, and nothing where every file simply goes', () {
      final sends = TextSends.fromJson(Hub.sendsFiles);
      String? said({List<String> links = const [], int heavy = 0, int empty = 0, int over = 0}) =>
          filesChosenWords(links: links, heavy: heavy, empty: empty, over: over, sends: sends);
      expect(said(), isNull);
      expect(
        said(links: ['Prices.xlsx']),
        'Prices.xlsx goes as a link at the end of the text: a text itself carries only pictures, small PDFs '
        'and contacts. The link works for 30 days.',
      );
      expect(
        said(links: ['a.xlsx', 'b.docx']),
        allOf(startsWith('2 files go as links at the end of the text:'), endsWith('The links work for 30 days.')),
      );
      expect(said(over: 2), 'A text carries 5 pictures and files at the most: the others were left out.');
      expect(said(heavy: 1), "One was left out: too big. A text's pictures and files are 4.5 MB together at the most.");
      expect(said(empty: 2), '2 were left out: there is nothing in it.');
    });

    test("a sent file's name, and that it went as a link, are read with the text", () {
      final text = TextMessage.fromJson(
        Hub.aText(
          't9',
          pat,
          'Here are the prices\nhttps://hub.example.com/f/abc/Prices.xlsx',
          atMs: 1,
          inbound: false,
          pictures: ['application/pdf', Hub.typeOf('Prices.xlsx')],
          names: {0: 'Menu.pdf', 1: 'Prices.xlsx'},
          asLinks: {1},
        ),
      );
      expect(
        [for (final one in text.pictures) (one.kind, one.name, one.link)],
        [('pages', 'Menu.pdf', false), ('sheet', 'Prices.xlsx', true)],
      );
      // a hub from before files names neither
      final old = TextPicture.fromJson(const {'n': 0, 'type': 'image/jpeg', 'image': true, 'kind': 'picture'});
      expect((old.name, old.link), ('', false));
    });

    test('what the hub refuses a file with is said in words', () {
      expect(textRefusal(Refusal.badFile), contains('empty or did not arrive whole'));
      expect(textRefusal(Refusal.tooMany), contains('pictures and files'));
    });
  });

  group('the button beside the box', () {
    testWidgets('offers no file on a hub from before files in a text: it would send the text without it', (
      tester,
    ) async {
      final files = Files([]);
      await pumpTexts(tester, pick: Chooser([]).call, pickFile: files.call, hub: picturesOn);
      await tapKey(tester, 'text-thread:$lee');
      expect(tester.widget<IconButton>(key('text-attach')).tooltip, 'Add a picture');
      await tapKey(tester, 'text-attach');
      expect(key('text-attach-library'), findsOneWidget);
      expect(key('text-attach-file'), findsNothing);
      expect(files.asked, isEmpty);
      await stop(tester);
    });

    testWidgets('says why on a hub that cannot be reached yet, and opens nothing', (tester) async {
      final files = Files([]);
      await pumpTexts(
        tester,
        pickFile: files.call,
        hub: (hub) {
          twoConversations(hub);
          hub.textSend = {...Hub.sendsFiles, 'pictures': false, 'files': false};
        },
      );
      await tapKey(tester, 'text-thread:$lee');
      await tapKey(tester, 'text-attach');
      expect(
        find.descendant(of: key('text-pick-said'), matching: find.textContaining('A picture or a file cannot go yet')),
        findsOneWidget,
      );
      expect(key('text-attach-file'), findsNothing);
      expect(files.asked, isEmpty);
      await stop(tester);
    });

    testWidgets('a PDF goes in the text and a spreadsheet as a link: each tile says which, before it goes', (
      tester,
    ) async {
      final files = Files([
        [file('Menu.pdf', size: 248400), file('Prices.xlsx', size: 9000, fill: 3)],
      ]);
      final (t, _) = await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      t.hub.textSentCards['Menu.pdf'] = {'is': 'pages', 'pages': 2, 'more': 0};
      t.hub.textSentCards['Prices.xlsx'] = {
        'is': 'sheet',
        'of': 'excel',
        'sheets': [
          {
            'name': 'Catering',
            'rows': [
              ['Dish', 'Tray'],
              ['Egg rolls', '45.00'],
            ],
            'more': false,
            'all': 2,
          },
        ],
        'more': 0,
      };
      await tapKey(tester, 'text-thread:$lee');
      expect(tester.widget<IconButton>(key('text-attach')).tooltip, 'Add a picture or a file');
      await chooseFile(tester);
      expect(files.asked, [4500000], reason: 'a file heavier than a text carries is not even read');
      expect(find.descendant(of: key('text-picked:0'), matching: find.text('Menu.pdf')), findsOneWidget);
      expect(way(tester, 0), '248 KB · in the text');
      expect(find.descendant(of: key('text-picked:1'), matching: find.text('Prices.xlsx')), findsOneWidget);
      expect(way(tester, 1), '9 KB · as a link');
      // why, said once over the box, where the box and Send stay in reach
      expect(
        find.descendant(
          of: key('text-pick-said'),
          matching: find.textContaining('Prices.xlsx goes as a link at the end of the text'),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(key('text-pick-said')).bottom, lessThanOrEqualTo(tester.getRect(key('text-box')).top));
      expect(tester.widget<IconButton>(key('text-send')).onPressed, isNotNull, reason: 'a file needs no words');
      await tester.enterText(key('text-box'), 'Our catering menu and prices');
      await tester.pumpAndSettle();
      await tapKey(tester, 'text-send');
      final (to, sent) = t.hub.textPosts.single;
      expect((to, sent['body']), (lee, 'Our catering menu and prices'));
      expect(sent.containsKey('pictures'), isFalse, reason: 'no picture was chosen');
      expect(sent['files'], [
        {'name': 'Menu.pdf', 'data': base64Encode(List.filled(248400, 7))},
        {'name': 'Prices.xlsx', 'data': base64Encode(List.filled(9000, 3))},
      ]);
      expect(key('text-picked'), findsNothing, reason: 'they went with the text');
      expect(key('text-pick-said'), findsNothing);
      // the text shows at once: each file under its name, the hub reads them as it reads a customer's
      final id = sent['id'] as String;
      expect(tester.widget<Text>(key('text-file-name:$id/0')).data, 'Menu.pdf');
      expect(tester.widget<Text>(key('text-file-name:$id/1')).data, 'Prices.xlsx · Sent as a link');
      expect(key('text-pages:$id/0'), findsOneWidget);
      expect(find.descendant(of: key('text-sheet:$id/1'), matching: find.text('Egg rolls')), findsOneWidget);
      // the link is in the words, as it went (a text's words are there twice: to read and to select)
      expect(find.textContaining('/Prices.xlsx'), findsWidgets);
      await stop(tester);
    });

    testWidgets('a file comes off again, and what is left goes', (tester) async {
      final files = Files([
        [file('Menu.pdf'), file('Dana.vcf', size: 300)],
      ]);
      final (t, _) = await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await chooseFile(tester);
      expect(key('text-pick-said'), findsNothing, reason: 'both simply go in the text: there is nothing to say');
      await tapKey(tester, 'text-picked-off:0');
      expect(find.descendant(of: key('text-picked:0'), matching: find.text('Dana.vcf')), findsOneWidget);
      expect(key('text-picked:1'), findsNothing);
      await tapKey(tester, 'text-send');
      expect([for (final one in t.hub.textPosts.single.$2['files'] as List) (one as Map)['name']], ['Dana.vcf']);
      await stop(tester);
    });

    testWidgets('pictures and files go in one text, the pictures as pictures', (tester) async {
      final chooser = Chooser([
        [picture(1)],
      ]);
      final files = Files([
        // a picture chosen among the files comes fitted, and goes like one from the photos
        [file('Menu.pdf'), PickedFile('dish.png', 70, picture(2), fitted: picture(2))],
      ]);
      final (t, _) = await pumpTexts(tester, pick: chooser.call, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await tapKey(tester, 'text-attach');
      await tapKey(tester, 'text-attach-library');
      expect(chooser.asked, [(PictureFrom.library, 5)]);
      await chooseFile(tester);
      expect(key('text-picked:2'), findsOneWidget);
      expect(key('text-picked-way:1'), findsOneWidget);
      expect(key('text-picked-way:2'), findsNothing, reason: 'the picture is a picture: it has no line');
      await tapKey(tester, 'text-send');
      final sent = t.hub.textPosts.single.$2;
      expect(sent['pictures'], [base64Encode(picture(1)), base64Encode(picture(2))]);
      expect([for (final one in sent['files'] as List) (one as Map)['name']], ['Menu.pdf']);
      await stop(tester);
    });

    testWidgets('a Mac opens its file chooser at once: a picture and a file are both chosen there', (tester) async {
      final chooser = Chooser([]);
      final files = Files([
        [PickedFile('dish.jpg', 70, picture(1), fitted: picture(1)), file('Prices.xlsx')],
      ]);
      await pumpTexts(tester, pick: chooser.call, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await tapKey(tester, 'text-attach');
        expect(key('text-attach-file'), findsNothing);
        expect(chooser.asked, isEmpty);
        expect(files.asked, [4500000]);
        expect(key('text-picked:0'), findsOneWidget);
        expect(way(tester, 1), '2 KB · as a link');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await stop(tester);
    });

    testWidgets('what cannot go is left out and said: too many, too big, nothing in it', (tester) async {
      final files = Files([
        [file('a.pdf'), file('b.pdf'), file('c.pdf'), file('d.pdf')],
        [
          const PickedFile('Film.mov', 80000000, null), // heavier than a text carries: not read
          PickedFile('Empty.pdf', 0, Uint8List(0)),
          file('e.pdf'),
          file('f.pdf'),
        ],
      ]);
      await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await chooseFile(tester);
      await chooseFile(tester);
      await tester.drag(key('text-picked'), const Offset(-600, 0)); // the row slides: the last ones are at its end
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('text-picked:4'), matching: find.text('e.pdf')), findsOneWidget);
      expect(key('text-picked:5'), findsNothing);
      final said = tester
          .widget<Text>(find.descendant(of: key('text-pick-said'), matching: find.bySubtype<Text>()))
          .data!;
      expect(said, contains('A text carries 5 pictures and files at the most: the others were left out.'));
      expect(said, contains('One was left out: too big.'));
      expect(said, contains('One was left out: there is nothing in it.'));
      await tapKey(tester, 'text-attach');
      expect(find.text('A text carries 5 pictures and files at the most.'), findsOneWidget);
      expect(files.asked.length, 2, reason: 'the file chooser is not opened for a sixth');
      await stop(tester);
    });

    testWidgets('files too big together: the one that does not fit is left out', (tester) async {
      final files = Files([
        [file('One.pdf', size: 2500000), file('Two.pdf', size: 2500000), file('Dana.vcf', size: 300)],
      ]);
      await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await chooseFile(tester);
      expect(find.descendant(of: key('text-picked:0'), matching: find.text('One.pdf')), findsOneWidget);
      expect(find.descendant(of: key('text-picked:1'), matching: find.text('Dana.vcf')), findsOneWidget);
      expect(way(tester, 0), '2.5 MB · as a link', reason: 'no phone company carries that much in a text');
      expect(way(tester, 1), '300 bytes · in the text');
      expect(find.textContaining('One was left out: too big.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a device that will not open its files says so, and what was chosen stays', (tester) async {
      final files = Files([
        [file('Menu.pdf')],
      ]);
      await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await chooseFile(tester);
      await chooseFile(tester); // no answer left: it throws, as a device that says no does
      expect(find.text('The files could not be opened on this device.'), findsOneWidget);
      expect(key('text-picked:0'), findsOneWidget);
      expect(tester.widget<IconButton>(key('text-attach')).onPressed, isNotNull);
      await stop(tester);
    });

    testWidgets('a hub that will not take the files says why, and they stay by the box', (tester) async {
      final files = Files([
        [file('Prices.xlsx')],
      ]);
      final (t, _) = await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await chooseFile(tester);
      t.hub.refuseText = (409, 'no_way', "That file needs the hub's way in from the internet.");
      await tapKey(tester, 'text-send');
      expect(find.textContaining('A file cannot go yet'), findsOneWidget);
      expect(key('text-picked:0'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // the bar that said so goes
      await tester.pumpAndSettle();
      t.hub.refuseText = (422, 'bad_file', 'A file came with nothing in it.');
      await tapKey(tester, 'text-send');
      expect(
        find.text('One of those files is empty or did not arrive whole. Take it off and send it again.'),
        findsOneWidget,
      );
      expect(key('text-picked:0'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a link takes letters of the text: words that leave it no room are too long', (tester) async {
      final files = Files([
        [file('Prices.xlsx')],
      ]);
      await pumpTexts(tester, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await tester.enterText(key('text-box'), 'x' * (textMax - 40));
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(key('text-send')).onPressed, isNotNull);
      await chooseFile(tester);
      expect(find.text('Too long for one text'), findsOneWidget);
      expect(tester.widget<IconButton>(key('text-send')).onPressed, isNull);
      await tapKey(tester, 'text-picked-off:0');
      expect(tester.widget<IconButton>(key('text-send')).onPressed, isNotNull);
      await stop(tester);
    });

    testWidgets('on a phone a picture, two files and a long text fit: the row slides, nothing is cut', (tester) async {
      final chooser = Chooser([
        [picture(1)],
      ]);
      final files = Files([
        [file('Catering menu for the Winchester rotary club.pdf'), file('Prices.xlsx')],
      ]);
      await pumpTexts(tester, pick: chooser.call, pickFile: files.call, hub: filesOn, size: const Size(320, 640));
      await tapKey(tester, 'text-thread:$lee');
      await tapKey(tester, 'text-attach');
      await tapKey(tester, 'text-attach-library');
      await chooseFile(tester);
      await tester.enterText(key('text-box'), 'These are the party platters and what they cost, as we said.');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(key('text-send')).right, lessThanOrEqualTo(320));
      expect(tester.getRect(key('text-picked:1')).height, tester.getRect(key('text-picked:0')).height);
      await tester.drag(key('text-picked'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(key('text-picked:2'), findsOneWidget);
      await stop(tester);
    });
  });
}
