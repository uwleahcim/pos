// How the seven biggest screens are put together (audit of 2026-11-29, workstream 7, item 3; the seventh,
// the print layout editor, after the review of 2026-12-06).
//
// The home screen (`orders_screen.dart`, 2,600 lines), the order screen (`order_screen.dart`, 5,200), the
// menu (`menu_panel.dart`, 3,400), Location (`location_settings_screen.dart`, 2,900), the menu editor
// (`menu_editor.dart`, 2,650), the floor map (`floor_view.dart`, 2,500) and the print layout editor
// (`print_layouts_screen.dart`, 4,250) were one file each, with one State that did everything. Each is now
// the list of its files, its widget, and the start and the end of its State; the rest is in the folder
// beside it (`orders/`, `order/`, `menu/`, `location_settings/`, `menu_editor/`, `floor/`,
// `print_layouts/`): a file for each thing the screen does, a mixin on the class in `state.dart`
// that holds what more than one of them reads, and the widgets it is drawn with in files of their own.
// These tests hold it that way: a method written back into the State, a file the screen does not name, or
// a part grown into another big file fails here by name.
//
// Three settings screens followed (audit of 2026-12-08, item 12), each a file of 1,500 lines or more with
// one State: this terminal's Settings (`settings_screen.dart`, 1,500, now with `settings/`), the kitchen
// printers (`printers_screen.dart`, 1,515, with `printers/`) and the hub's keys (`hub_keys_screen.dart`,
// 1,931, with `hub_keys/`). They are held the same way.
//
// What the screens do is held by the tests of what they do, untouched by the split; what reads the seven
// things the home screen keeps is held by stale_read_test.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One screen: its library file, the folder its parts are in, its State, and the only methods that State
/// declares itself (its start and its end, and what those hand to somebody as a listener).
typedef Screen = ({String file, String folder, String state, String core, List<String> own});

const screens = <Screen>[
  (
    file: 'lib/screens/orders_screen.dart',
    folder: 'lib/screens/orders',
    state: '_OrdersScreenState',
    core: '_OrdersCore',
    own: ['initState', 'didChangeDependencies', 'dispose', '_onOutbox', '_onOpensOn'],
  ),
  (
    file: 'lib/screens/order_screen.dart',
    folder: 'lib/screens/order',
    state: '_OrderScreenState',
    core: '_OrderCore',
    own: ['initState', 'dispose'],
  ),
  (
    file: 'lib/screens/menu_panel.dart',
    folder: 'lib/screens/menu',
    state: '_MenuPanelState',
    core: '_MenuPanelCore',
    own: ['initState', 'didUpdateWidget', 'dispose'],
  ),
  (
    file: 'lib/screens/location_settings_screen.dart',
    folder: 'lib/screens/location_settings',
    state: '_LocationSettingsScreenState',
    core: '_LocationSettingsCore',
    own: ['initState', 'dispose'],
  ),
  (
    // (its State is public: whoever holds the map's key calls `refresh`, which is in `floor/reading.dart`)
    file: 'lib/screens/floor_view.dart',
    folder: 'lib/screens/floor',
    state: 'FloorViewState',
    core: '_FloorCore',
    own: ['initState', 'didChangeDependencies', 'dispose', '_onOutbox'],
  ),
  (
    file: 'lib/screens/menu_editor.dart',
    folder: 'lib/screens/menu_editor',
    state: '_MenuEditorScreenState',
    core: '_MenuEditorCore',
    own: ['initState'],
  ),
  (
    file: 'lib/screens/print_layouts_screen.dart',
    folder: 'lib/screens/print_layouts',
    state: '_PrintLayoutsScreenState',
    core: '_PrintLayoutsCore',
    own: ['initState', 'dispose'],
  ),
  (
    file: 'lib/screens/settings_screen.dart',
    folder: 'lib/screens/settings',
    state: '_SettingsScreenState',
    core: '_SettingsCore',
    own: ['initState', 'dispose'],
  ),
  (
    file: 'lib/screens/printers_screen.dart',
    folder: 'lib/screens/printers',
    state: '_PrintersScreenState',
    core: '_PrintersCore',
    own: ['initState', 'dispose'],
  ),
  (
    file: 'lib/screens/hub_keys_screen.dart',
    folder: 'lib/screens/hub_keys',
    state: '_HubKeysScreenState',
    core: '_HubKeysCore',
    own: ['initState', 'dispose'],
  ),
];

/// The most lines a screen's own file has: its imports, its files, its widget, and its State's start and end.
const mostOfAScreen = 400;

/// The most lines one part has. Past it the part does more than one thing: it is cut in two.
const mostOfAPart = 1000;

List<String> lines(String file) => File(file).readAsStringSync().split('\n');

/// The files a library names as its parts, as paths from the app's folder.
List<String> partsOf(String file) {
  final folder = file.substring(0, file.lastIndexOf('/'));
  final part = RegExp(r"^part '([^']+)';$");
  return [
    for (final line in lines(file))
      if (part.firstMatch(line) case final found?) '$folder/${found[1]}',
  ];
}

/// The methods a class of [file] declares itself, by name: what stands at a member's indent and opens a
/// parameter list. A field's initializer and a getter open none there.
List<String> methodsOf(String file, String type) {
  final all = lines(file);
  final from = all.indexWhere((line) => line.startsWith('class $type '));
  final to = all.indexWhere((line) => line == '}', from);
  final method = RegExp(r'^  (?=\S)(?!//|@|final |late |static |const |var )[\w<>?,.() ]*?\b(\w+)\(');
  return [
    for (final line in all.sublist(from + 1, to))
      if (method.firstMatch(line) case final found?) found[1]!,
  ];
}

void main() {
  for (final screen in screens) {
    final name = screen.file.split('/').last;
    final library = name.replaceAll('.dart', '');

    group(name, () {
      test('stays small: what it imports, the files it is made of, its widget, and its State\'s start and end', () {
        expect(
          lines(screen.file).length,
          lessThan(mostOfAScreen),
          reason: 'what the screen does goes into the file of its part under ${screen.folder}/',
        );
      });

      test('is made of every file under ${screen.folder}/, and of nothing else', () {
        final there = Directory(screen.folder).listSync(recursive: true).whereType<File>().map((f) => f.path).toSet();
        final named = partsOf(screen.file);
        expect(named, isNotEmpty);
        expect(
          named.toSet(),
          there,
          reason: 'a file under ${screen.folder}/ that $name does not name is no part of it',
        );
        for (final file in there) {
          expect(lines(file).first, "part of '../$name';", reason: file);
        }
      });

      test('its State declares its start and its end, and nothing else', () {
        final head = lines(screen.file).firstWhere((line) => line.startsWith('class ${screen.state} '));
        expect(head, startsWith('class ${screen.state} extends ${screen.core}'));
        expect(
          lines('${screen.folder}/state.dart'),
          contains(startsWith('abstract class ${screen.core} extends State<')),
          reason: 'what more than one part reads is in ${screen.folder}/state.dart',
        );
        expect(
          methodsOf(screen.file, screen.state),
          screen.own,
          reason:
              'a new method goes into the file of its part under ${screen.folder}/ '
              '(or a new file there, a mixin on ${screen.core} that ${screen.state} mixes in)',
        );
      });

      test('no part of it is a big file again', () {
        for (final file in partsOf(screen.file)) {
          expect(
            lines(file).length,
            lessThan(mostOfAPart),
            reason: '$file has grown past one thing: cut it in two ($library names both)',
          );
        }
      });
    });
  }

  group('what the Settings screen draws', () {
    // Its `build` was one method of 800 lines when the screen was taken apart (audit of 2026-12-08, item 12):
    // every row of every section, written out in one list. A row is a method now, in the part that keeps
    // what the row shows (`role.dart`, `security.dart`, `faces.dart`, `calls.dart`, `printing.dart`, `light.dart`), and
    // `view.dart` says which rows there are and in which order.
    const folder = 'lib/screens/settings';
    final member = RegExp(r'^  (?=\S)(?!//|@|final |late |static |const |var )[\w<>?,.() ]*?\b(\w+)\(');

    /// The longest run of lines inside a member of [file]: a member's head and its end stand two spaces in,
    /// and what is inside it stands further in.
    int longestBody(String file) {
      var longest = 0, run = 0;
      for (final line in lines(file)) {
        run = line.startsWith('    ') || line.isEmpty ? run + 1 : 0;
        if (run > longest) longest = run;
      }
      return longest;
    }

    test('no method of it is longer than one row', () {
      for (final file in partsOf('lib/screens/settings_screen.dart')) {
        expect(
          longestBody(file),
          lessThan(130),
          reason: '$file: a method that draws more than one row is cut into a method for each',
        );
      }
    });

    test('the view names the rows and draws only what no part keeps', () {
      final declared = [
        for (final line in lines('$folder/view.dart'))
          if (member.firstMatch(line) case final found?) found[1]!,
      ];
      expect(declared, [
        '_terminalRows',
        '_sections',
        '_bar',
        'build',
      ], reason: 'a new row is a method of the part that keeps what it shows, and is named in `_sections`');
      final sections = lines('$folder/view.dart').join('\n');
      for (final row in [
        '_terminalRows()',
        '_relayRows(theme, scheme)',
        '_billPrinterSection(theme, scheme)',
        '_opensOnRow(theme, scheme)',
        '_standbyRow(theme, scheme)',
        '_pickupBoardRow(theme, scheme)',
        '_guestDisplayRow(theme, scheme)',
        '_kitchenScreenRow(theme, scheme)',
        '_idleLockRow(theme, scheme)',
        '_signOutRow()',
        '_thisScreenRow(scheme)',
        '_encryptedRow(scheme)',
        '_faceRow()',
        '_keepOnRow()',
        '_roomLightRow()',
        '_phoneRows(theme, scheme)',
      ]) {
        expect(sections, contains(row), reason: 'the row is drawn by its part and named in the view');
      }
    });
  });

  // The hub's feed tells of a change once. A screen that goes by it asks by itself every half minute, or two seconds
  // after a read that came to nothing: where it says so (`SafetyPoll.missed`, lib/live.dart).
  test('every screen that asks at a pace says when what it asked came to nothing', () {
    final paced = [
      for (final file in Directory('lib/screens').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains('_poll.asked()')) file,
    ];
    expect(paced, hasLength(greaterThan(10)));
    expect([
      for (final file in paced)
        if (!file.readAsStringSync().contains('_poll.missed()')) file.path,
    ], isEmpty);
  });

  group('the home screen\'s readings', () {
    // Eight things are read when the hub says they changed and now and then while it cannot say: each by
    // a `Stale` or a `StaleRead` (lib/stale_read.dart), none by a flag and a time of its own again.
    final all = [
      for (final file in partsOf('lib/screens/orders_screen.dart')) ...lines(file),
      ...lines('lib/screens/orders_screen.dart'),
    ].where((line) => !line.trimLeft().startsWith('//')).toList();

    test('none keeps a flag and a time of its own', () {
      expect(all.where(RegExp(r'\bbool _\w*[Ss]tale\b').hasMatch), isEmpty, reason: 'it is a Stale: `mark()`, `due()`');
      expect(all.where(RegExp(r'\bDateTime _\w+Read\b').hasMatch), isEmpty, reason: 'a Stale keeps when it was read');
    });

    test('each of the eight goes by lib/stale_read.dart', () {
      // (one that marks itself has its type written out)
      final readers = RegExp(r'^\s+(?:late )?final (?:StaleRead<\S+> )?(_\w+Stale) = (StaleRead(?:<[^>]+>)?|Stale)\(');
      final found = {
        for (final line in all)
          if (readers.firstMatch(line) case final found?) found[1]!: found[2]!,
      };
      expect(found.keys.toSet(), {
        '_quotesStale',
        '_notesStale',
        '_waitStale',
        '_bookStale',
        '_onlineStale',
        '_textsStale',
        '_shipdayStale',
        '_machineStale',
      });
      // the notes and the texts read by themselves (who is signed in, what is on the screen), and how the
      // hub's machine is goes to the api, for every cloud there is: the gate alone
      expect(found.entries.where((entry) => entry.value == 'Stale').map((entry) => entry.key).toSet(), {
        '_notesStale',
        '_textsStale',
        '_machineStale',
      });
    });
  });
}
