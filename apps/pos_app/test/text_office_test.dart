import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/text_files.dart';
import 'package:pos_app/texts.dart';

import 'hub.dart';
import 'text_files_test.dart' show carrying;
import 'texts_test.dart' show key, pat, pumpTexts, tapKey;

/// Office files in a text (docs/text-inbox.md, "Office files"). The owner, 2026-12-13: "For texting,
/// expand attachments to support most common attachment types like pdf, excel."
///
/// - A spreadsheet shows its first cells in the conversation; a tap shows every sheet the hub read.
/// - A Word file, a presentation and an RTF file show their words, under what they are.
/// - An Office file from before 2007, or one with a password, is named and not opened.
/// - A file a phone company handed over as "some bytes" is asked of the hub, which reads it by what it
///   holds. The hub reads every file; these tests are about the screens.

const excel = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const word = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const powerpoint = 'application/vnd.openxmlformats-officedocument.presentationml.presentation';

/// A price list of two sheets, as the hub read it; a third sheet it did not read.
const prices = {
  'is': 'sheet',
  'of': 'excel',
  'sheets': [
    {
      'name': 'Catering',
      'rows': [
        ['Dish', 'Half tray', 'Full tray', 'Serves'],
        ['Egg rolls', '45.00', '85.00', '20'],
        ['Pork fried rice', '40.00', '75.00', '15'],
        ['General Gao chicken', '65.00', '120.00', '15'],
        ['Beef with broccoli', '70.00', '130.00', '15'],
      ],
      'more': false,
      'all': 5,
    },
    {
      'name': 'Drinks',
      'rows': [
        ['Soda', '2.50'],
      ],
      'more': true,
      'all': null,
    },
  ],
  'more': 1,
};

/// A hub that reads what a file is, whatever it was called: it knows of files in the staff's texts.
void Function(Hub hub) reading(void Function(Hub hub) and) => (hub) {
  hub.textSend = {...Hub.sendsFiles};
  and(hub);
};

void main() {
  group('the words', () {
    test('an Office file is sorted by what the hub calls it, and named in the list', () {
      final text = TextMessage.fromJson(Hub.aText('t1', pat, '', atMs: 1, pictures: [excel, word, powerpoint]));
      expect([for (final file in text.pictures) file.kind], [FileKind.sheet, FileKind.doc, FileKind.slides]);
      expect(filesWords(const ['sheet'], 1), 'A spreadsheet');
      expect(filesWords(const ['sheet', 'sheet'], 2), '2 spreadsheets');
      expect(filesWords(const ['doc'], 1), 'A document');
      expect(filesWords(const ['doc', 'doc', 'doc'], 3), '3 documents');
      expect(filesWords(const ['slides'], 1), 'A presentation');
      expect(filesWords(const ['slides', 'slides'], 2), '2 presentations');
      expect(filesWords(const ['sheet', 'pages'], 2), '2 attachments');
    });

    test('a spreadsheet as the hub read it: its sheets, their cells, and how much was left out', () {
      final card = TextCard.fromJson(prices);
      expect((card.isSheet, card.of, card.moreSheets, card.sheets.length), (true, 'excel', 1, 2));
      final first = card.sheets.first;
      expect((first.name, first.rows.length, first.columns, first.more), ('Catering', 5, 4, false));
      expect(first.rows[1], ['Egg rolls', '45.00', '85.00', '20']);
      expect((card.sheets[1].columns, card.sheets[1].more), (2, true));
      expect(sheetWords(card), 'Spreadsheet · 3 sheets');
      // a cell that is no word is read as one, and a row that is no row is left out
      final odd = CardSheet.fromJson(const {
        'name': 'Odd',
        'rows': [
          ['a', 7, null, 2.5],
          'not a row',
        ],
      });
      expect(odd.rows, [
        ['a', '7', '', '2.5'],
      ]);
    });

    test('how much of a spreadsheet there is, in words', () {
      TextCard of(String what, int rows, {bool more = false}) => TextCard(
        what: 'sheet',
        of: what,
        sheets: [
          CardSheet(
            rows: [
              for (var r = 0; r < rows; r++) ['$r'],
            ],
            more: more,
          ),
        ],
      );
      expect(sheetWords(of('excel', 1)), 'Spreadsheet · 1 row');
      expect(sheetWords(of('excel', 12)), 'Spreadsheet · 12 rows');
      expect(sheetWords(of('csv', 200, more: true)), 'CSV · the first 200 rows');
      expect(sheetWords(const TextCard(what: 'sheet', of: 'excel')), 'Spreadsheet');
    });

    test("what a document's words are out of", () {
      final letter = TextCard.fromJson(const {'is': 'words', 'of': 'word', 'words': 'Dear Mike', 'more': false});
      expect((letter.isWords, letter.words, documentWords(letter)), (true, 'Dear Mike', 'Word document'));
      final deck = TextCard.fromJson(const {'is': 'words', 'of': 'powerpoint', 'words': 'Menu', 'slides': 12});
      expect(documentWords(deck), 'Presentation · 12 slides');
      expect(documentWords(const TextCard(what: 'words', of: 'powerpoint', slides: 1)), 'Presentation · 1 slide');
      expect(documentWords(const TextCard(what: 'words', of: 'powerpoint')), 'Presentation');
      expect(documentWords(const TextCard(what: 'words', of: 'rtf')), 'Document');
      expect(documentWords(const TextCard(what: 'words')), '', reason: 'a plain text file is only its words');
      final old = TextCard.fromJson(const {'is': 'file', 'of': 'old'});
      expect((old.isOld, old.isSheet, old.isWords), (true, false, false));
      expect(TextCard.fromJson(const {'is': 'file'}).isOld, isFalse);
    });
  });

  group('in a conversation', () {
    testWidgets("a spreadsheet shows its first cells, and a tap shows every sheet the hub read", (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: carrying([excel], words: 'Our catering prices', and: (hub) => hub.textCards['t1/0'] = prices),
      );
      expect(find.textContaining('Our catering prices'), findsOneWidget); // its line of the list
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['card t1/0']);
      final card = key('text-sheet:t1/0');
      expect(find.descendant(of: card, matching: find.text('Spreadsheet · 3 sheets')), findsOneWidget);
      // the first four rows and three columns of the first sheet, small
      for (final shown in ['Dish', 'Full tray', 'Egg rolls', 'General Gao chicken', '120.00']) {
        expect(
          find.descendant(of: card, matching: find.text(shown)),
          findsOneWidget,
          reason: shown,
        );
      }
      for (final hidden in ['Serves', 'Beef with broccoli', 'Soda']) {
        expect(
          find.descendant(of: card, matching: find.text(hidden)),
          findsNothing,
          reason: hidden,
        );
      }
      await tester.tap(card);
      await tester.pumpAndSettle();
      final all = key('text-sheet-large');
      expect(tester.widget<Text>(key('text-sheet-name:0')).data, 'Catering');
      expect(tester.widget<Text>(key('text-sheet-name:1')).data, 'Drinks');
      for (final shown in ['Serves', 'Beef with broccoli', '130.00', 'Soda', '2.50']) {
        expect(
          find.descendant(of: all, matching: find.text(shown)),
          findsOneWidget,
          reason: shown,
        );
      }
      expect(
        find.descendant(of: all, matching: find.text('The sheet goes on: only its first rows and columns are shown.')),
        findsOneWidget,
      );
      expect(find.descendant(of: all, matching: find.text('One more sheet is not shown.')), findsOneWidget);
      await tester.tap(find.descendant(of: all, matching: find.byTooltip('Close')));
      await tester.pumpAndSettle();
      expect(all, findsNothing);
      await stop(tester);
    });

    testWidgets('a long, wide sheet opens on a phone: it is pushed sideways and down, nothing is cut', (tester) async {
      final wide = {
        'is': 'sheet',
        'of': 'csv',
        'sheets': [
          {
            'name': '',
            'rows': [
              for (var r = 0; r < 200; r++) [for (var c = 0; c < 12; c++) 'row $r, column $c'],
            ],
            'more': true,
            'all': null,
          },
        ],
        'more': 0,
      };
      await pumpTexts(
        tester,
        size: const Size(320, 640),
        hub: carrying(['text/csv'], and: (hub) => hub.textCards['t1/0'] = wide),
      );
      await tapKey(tester, 'text-thread:$pat');
      final card = key('text-sheet:t1/0');
      expect(find.descendant(of: card, matching: find.text('CSV · the first 200 rows')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final all = key('text-sheet-large');
      expect(find.descendant(of: all, matching: find.text('row 0, column 0')), findsOneWidget);
      expect(
        find.descendant(of: all, matching: find.text('row 150, column 0')),
        findsNothing,
        reason: 'only the rows on the screen are drawn',
      );
      expect(tester.getRect(all).right, lessThanOrEqualTo(320));
      await stop(tester);
    });

    // They were as wide as the widest table, and ran off the side of a phone with it.
    testWidgets('what is said of a sheet is read on a phone without pushing the sheet sideways', (tester) async {
      const wide = 320.0;
      await pumpTexts(
        tester,
        size: const Size(wide, 640),
        hub: carrying([excel], and: (hub) => hub.textCards['t1/0'] = prices),
      );
      await tapKey(tester, 'text-thread:$pat');
      await tester.tap(key('text-sheet:t1/0'));
      await tester.pumpAndSettle();
      final all = key('text-sheet-large');
      expect(
        tester.getRect(find.descendant(of: all, matching: find.text('Full tray'))).right,
        greaterThan(wide),
        reason: 'the table itself is wider than the phone',
      );
      final box = tester.getRect(find.descendant(of: all, matching: find.byType(Material)).first);
      for (final said in [
        'Catering',
        'The sheet goes on: only its first rows and columns are shown.',
        'One more sheet is not shown.',
      ]) {
        final at = tester.getRect(find.descendant(of: all, matching: find.text(said)));
        expect(box.expandToInclude(at), box, reason: said);
      }
      await stop(tester);
    });

    testWidgets('an empty spreadsheet says so', (tester) async {
      await pumpTexts(
        tester,
        hub: carrying([
          excel,
        ], and: (hub) => hub.textCards['t1/0'] = {'is': 'sheet', 'of': 'excel', 'sheets': <Object>[], 'more': 0}),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(
        find.descendant(of: key('text-sheet:t1/0'), matching: find.text('Nothing is written in it')),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets("a Word file and a presentation show their words, under what they are", (tester) async {
      await pumpTexts(
        tester,
        hub: carrying(
          [word, powerpoint],
          and: (hub) {
            hub.textCards['t1/0'] = {
              'is': 'words',
              'of': 'word',
              'words': 'Catering agreement\nDeposit of 30% on booking',
              'more': true,
            };
            hub.textCards['t1/1'] = {
              'is': 'words',
              'of': 'powerpoint',
              'words': 'Slide 1\nSpring menu',
              'more': false,
              'slides': 3,
            };
          },
        ),
      );
      expect(find.text('2 attachments'), findsOneWidget); // the list's line: a document and a presentation
      await tapKey(tester, 'text-thread:$pat');
      final letter = key('text-words:t1/0'), deck = key('text-words:t1/1');
      expect(find.descendant(of: letter, matching: find.text('Word document')), findsOneWidget);
      expect(
        find.descendant(of: letter, matching: find.text('Catering agreement\nDeposit of 30% on booking')),
        findsOneWidget,
      );
      expect(find.descendant(of: deck, matching: find.text('Presentation · 3 slides')), findsOneWidget);
      expect(find.descendant(of: deck, matching: find.text('Slide 1\nSpring menu')), findsOneWidget);
      await tester.tap(letter);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: key('text-words-large'),
          matching: find.text('Catering agreement\nDeposit of 30% on booking\n…'),
        ),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('an Office file from before 2007, or with a password, is named and not opened', (tester) async {
      await pumpTexts(
        tester,
        hub: carrying(['application/vnd.ms-excel'], and: (hub) => hub.textCards['t1/0'] = {'is': 'file', 'of': 'old'}),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(
        find.descendant(
          of: key('text-file-old:t1/0'),
          matching: find.text('An Office file from before 2007, or one with a password. The POS does not open it.'),
        ),
        findsOneWidget,
      );
      await tester.tap(key('text-file-old:t1/0'));
      await tester.pumpAndSettle();
      expect(key('text-sheet-large'), findsNothing);
      await stop(tester);
    });

    testWidgets('a file that came as "some bytes" is asked of the hub, which reads it by what it holds', (
      tester,
    ) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: reading(
          carrying(
            ['application/octet-stream', 'application/zip'],
            and: (hub) {
              hub.textCards['t1/0'] = prices; // a spreadsheet under no name of its own
              hub.textCards['t1/1'] = {'is': 'file'};
            },
          ),
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, containsAll(['card t1/0', 'card t1/1']));
      expect(find.descendant(of: key('text-sheet:t1/0'), matching: find.text('Egg rolls')), findsOneWidget);
      expect(
        find.descendant(
          of: key('text-file-unread:t1/1'),
          matching: find.text('A file the POS does not show (application/zip).'),
        ),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('a spreadsheet the hub could not read is named', (tester) async {
      await pumpTexts(tester, hub: carrying([excel], and: (hub) => hub.textCards['t1/0'] = {'is': 'file'}));
      await tapKey(tester, 'text-thread:$pat');
      expect(
        find.descendant(
          of: key('text-file-unread:t1/0'),
          matching: find.text('A spreadsheet the POS cannot open ($excel).'),
        ),
        findsOneWidget,
      );
      await stop(tester);
    });
  });
}
