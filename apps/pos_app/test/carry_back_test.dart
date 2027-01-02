// The new pieces of the reports, the menu editor and the print layout editor, carried to the screens that
// did not have them (docs/one-look.md):
//
// - an empty place says so in its middle, under a sign, on every screen;
// - a list to read keeps to a column on a wide screen, and its button with it;
// - how much of the most, or of all, is a tint on the row: how far a note is seen, how far apart the places
//   of a contest are;
// - the manager's log is a card for each day;
// - a paper comes out of its printer in the print log, too.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/grow_in.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/paper_feed.dart';
import 'package:pos_app/screens/reading_column.dart';
import 'package:pos_app/screens/shift_notes_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/shift_notes.dart';

import 'contests_test.dart' show maiTais, mondaySales, pumpContests;
import 'hub.dart';
import 'one_look_test.dart' show filesWith;
import 'print_log_test.dart' as prints show pumpLog;
import 'shift_notes_test.dart' show entry, fiveEntries, ms, note, pumpLog, pumpNotes, tall;

final _theme = PosTheme.light();

const _tablet = Size(1180, 820);
const _phone = Size(390, 844);

Finder _key(String key) => find.byKey(ValueKey(key));

/// The sign over the words keyed [key]: the icon of the [MiddleWords] they are in.
IconData? _signOver(WidgetTester tester, String key) {
  final middle = find.ancestor(of: _key(key), matching: find.byType(MiddleWords));
  if (middle.evaluate().isEmpty) return null;
  return tester.widget<MiddleWords>(middle).icon;
}

/// Where the words keyed [key] stand in the room under the bar at the top, from 0 (its top) to 1.
double _downTheBody(WidgetTester tester, String key) {
  final bar = tester.getBottomLeft(find.byType(AppBar)).dy;
  final whole = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  return (tester.getCenter(_key(key)).dy - bar) / (whole - bar);
}

double _share(WidgetTester tester, String key) {
  final meter = tester.widget(_key(key));
  return switch (meter) {
    MeterFill(:final share) => share,
    MeterBar(:final share) => share,
    _ => throw StateError('$key is no meter'),
  };
}

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.devicePixelRatio = 1;
    addTearDown(view.reset);
  });

  group('an empty place says so in its middle', () {
    testWidgets('a sign, the words under it, and the way out under those', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      var asked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme,
          home: Scaffold(
            body: MiddleWords(
              icon: Icons.cloud_off_outlined,
              words: 'The hub is not answering.',
              wordsKey: const ValueKey('said'),
              under: OutlinedButton(onPressed: () => asked++, child: const Text('Try again')),
            ),
          ),
        ),
      );
      final sign = tester.getCenter(find.byIcon(Icons.cloud_off_outlined));
      final words = tester.getCenter(_key('said'));
      final button = tester.getCenter(find.text('Try again'));
      expect(sign.dx, words.dx);
      expect(words.dx, button.dx);
      expect(sign.dy, lessThan(words.dy));
      expect(words.dy, lessThan(button.dy));
      expect(sign.dx, 400, reason: 'in the middle of the screen');
      expect(tester.widget<Text>(_key('said')).data, 'The hub is not answering.');
      await tester.tap(find.text('Try again'));
      expect(asked, 1);
    });

    test('no screen keeps a way of its own to say one thing in its middle', () {
      expect(filesWith('class _Says '), isEmpty, reason: 'MiddleWords (lib/screens/middle_words.dart) says it');
      for (final screen in [
        'contests_screen',
        'logbook_screen',
        'menu_costs',
        'orders_ahead_screen',
        'prep_list_screen',
        'print_log_screen',
        'runs_screen',
        'shift_notes_screen',
      ]) {
        // an empty place with MiddleWords itself, a place that could not be read with the piece that draws it
        // with MiddleWords (NotRead)
        expect(
          File('lib/screens/$screen.dart').readAsStringSync(),
          matches('MiddleWords\\(|NotRead(\\.because)?\\('),
          reason: screen,
        );
      }
    });

    testWidgets('no contest: a cup and the words, in the middle of the screen', (tester) async {
      await pumpContests(tester);
      expect(tester.widget<Text>(_key('contests-none')).data, 'No contest is running.');
      expect(_signOver(tester, 'contests-none'), Icons.emoji_events_outlined);
      expect(_downTheBody(tester, 'contests-none'), closeTo(0.5, 0.06));
      expect(tester.getCenter(_key('contests-none')).dx, 195);
    });

    testWidgets('no note: a note and the words, in the middle of the screen', (tester) async {
      final t = await terminal(tester, role: 'server');
      await pumpNotes(tester, t);
      expect(tester.widget<Text>(_key('notes-none')).data, 'No note is up.');
      expect(_signOver(tester, 'notes-none'), Icons.sticky_note_2_outlined);
      expect(_downTheBody(tester, 'notes-none'), closeTo(0.5, 0.06));
    });

    testWidgets('no note up, but some that came down: the words head the list of those', (tester) async {
      final t = await terminal(tester);
      t.hub.notesEarlier = [note('n0', 'Lobster is back.')..['ended_ms'] = ms(12)];
      await pumpNotes(tester, t, token: 'tok-admin');
      expect(_key('notes-none'), findsOneWidget);
      expect(_signOver(tester, 'notes-none'), isNull, reason: 'the screen is not empty');
      expect(_key('notes-earlier'), findsOneWidget);
      expect(tester.getTopLeft(_key('notes-none')).dy, lessThan(tester.getTopLeft(_key('notes-earlier')).dy));
    });

    testWidgets('an empty log: a book and the words under the box, and a search that finds nothing says so there', (
      tester,
    ) async {
      final t = await terminal(tester);
      await pumpLog(tester, t);
      expect(
        tester.widget<Text>(_key('log-told')).data,
        'Nothing is written yet. Write what the next manager should know.',
      );
      expect(_signOver(tester, 'log-told'), Icons.menu_book_outlined);
      expect(tester.getTopLeft(_key('log-told')).dy, greaterThan(tester.getBottomLeft(_key('log-find')).dy));
      // in the middle of the room between the box and the button, as on every empty screen
      double middle() {
        final said = find.descendant(of: find.byType(MiddleWords), matching: find.byType(Column));
        return tester.getRect(said).center.dy;
      }

      final room = (tester.getBottomLeft(_key('log-find')).dy, tester.getTopLeft(_key('log-write')).dy);
      expect(middle(), closeTo((room.$1 + room.$2) / 2, 8));

      t.hub.logbook = fiveEntries();
      await tester.enterText(_key('log-find'), 'lobster');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('log-told')).data, 'No entry holds that.');
      expect(_signOver(tester, 'log-told'), Icons.search_off);

      await tester.tap(_key('log-find-clear'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('log-told')).data, 'The newest first.');
      expect(_signOver(tester, 'log-told'), isNull, reason: 'over a list it is a line of small words, as it was');

      // a search that empties a list of entries: the box is the same box, and keeps the keyboard
      final box = find.descendant(of: _key('log-find'), matching: find.byType(EditableText));
      await tester.enterText(_key('log-find'), 'lobster');
      expect(tester.widget<EditableText>(box).focusNode.hasFocus, isTrue);
      final typedIn = tester.state(box);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('log-told')).data, 'No entry holds that.');
      expect(tester.state(box), same(typedIn));
      expect(tester.widget<EditableText>(box).focusNode.hasFocus, isTrue);
    });

    testWidgets('an empty log on a small phone with the keyboard up: the words are still there, a scroll away', (
      tester,
    ) async {
      final t = await terminal(tester);
      await pumpLog(tester, t, size: const Size(320, 480));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('log-told'), findsOneWidget);
      expect(_signOver(tester, 'log-told'), Icons.menu_book_outlined);
    });
  });

  group('a list to read keeps to a column', () {
    testWidgets('on a wide screen it is one report column wide, in the middle; on a phone the whole width', (
      tester,
    ) async {
      for (final (size, wide) in [(_tablet, ReadingColumn.atMost), (_phone, 390.0)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            theme: _theme,
            home: Scaffold(
              body: const ReadingColumn(child: SizedBox.expand(key: ValueKey('list'))),
              bottomNavigationBar: ReadingColumn.foot(
                button: FilledButton(key: const ValueKey('button'), onPressed: () {}, child: const Text('Write')),
              ),
            ),
          ),
        );
        final list = tester.getRect(_key('list'));
        final button = tester.getRect(_key('button'));
        expect(list.width, wide, reason: '$size');
        expect(list.center.dx, size.width / 2);
        expect(button.width, wide - 32, reason: 'the button ends 16 in from the column\'s edges');
        expect(button.center.dx, size.width / 2);
      }
    });

    testWidgets('the notes for the shift on a tablet: the notes and the button stand in one column', (tester) async {
      final t = await terminal(tester);
      t.hub.shiftNotes = [note('n1', '86 the sea bass. Push the duck: we have twelve.', stays: true)];
      await pumpNotes(tester, t, token: 'tok-admin', size: _tablet);
      final card = tester.getRect(_key('note:n1'));
      final button = tester.getRect(_key('note-write'));
      expect(card.width, ReadingColumn.atMost - 24);
      expect(card.center.dx, 590);
      expect(button.width, ReadingColumn.atMost - 32);
      expect(button.center.dx, 590);

      await pumpNotes(tester, t, token: 'tok-admin');
      expect(tester.getRect(_key('note:n1')).width, 390 - 24, reason: 'a phone keeps its width');
    });

    testWidgets("the manager's log on a tablet: the chips, the box, the days and the button in one column", (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.logbook = fiveEntries();
      await pumpLog(tester, t, size: _tablet);
      final box = tester.getRect(_key('log-find'));
      final card = tester.getRect(_key('log-card:2026-11-16'));
      final button = tester.getRect(_key('log-write'));
      expect(card.width, ReadingColumn.atMost - 24);
      expect(card.center.dx, 590);
      expect(box.width, ReadingColumn.atMost - 32, reason: 'in line with the words on the cards');
      expect(button.width, ReadingColumn.atMost - 32);
      expect(button.center.dx, 590);
    });

    testWidgets('the contests stand in the same column as the notes, the log and the orders ahead', (tester) async {
      // (it was 760 wide, the one list that was: its button and its cards jumped out as Contests was opened)
      await pumpContests(tester, token: 'tok-admin', size: _tablet, hub: maiTais);
      expect(find.byType(ReadingColumn), findsOneWidget);
      expect(tester.getRect(_key('contest:mai-tai-month')).width, ReadingColumn.atMost - 24);
      expect(tester.getRect(_key('contest-new')).width, ReadingColumn.atMost - 32);
    });
  });

  group('how much of the most is a tint on the row', () {
    test('how far a note is seen: none, some, everyone, and a hub that does not say how many there are', () {
      ShiftNote seen(List<String> by, List<String> waiting) => ShiftNote.fromJson({
        'id': 'n',
        'text': 'x',
        'seen': [
          for (final name in by) {'name': name, 'at_ms': 1},
        ],
        'waiting': waiting,
      });
      expect(seenShare(seen([], ['Amy', 'Ben']), 4), 0);
      expect(seenShare(seen(['Mike'], ['Amy', 'Ben', 'Holly']), 4), 0.25);
      expect(seenShare(seen(['Mike', 'Amy'], ['Ben', 'Holly']), 4), 0.5);
      expect(seenShare(seen(['Mike', 'Amy', 'Ben', 'Holly'], []), 4), 1);
      expect(seenShare(seen(['Mike'], ['Amy']), 0), 0.5, reason: 'of those it names');
      expect(seenShare(seen([], []), 0), 0);
      expect(seenShare(seen(['Mike', 'Amy', 'Ben'], ['Holly']), 2), 1, reason: 'never more than all');
    });

    testWidgets('the band under a note is filled as far as the staff have seen it, and still opens who has', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.shiftNotes = [
        note('n2', 'The walk-in cooler is being fixed at 4.', atMs: ms(15, 50)),
        note('n1', '86 the sea bass.', stays: true, seenBy: ['s3', 's1']),
      ];
      await pumpNotes(tester, t, token: 'tok-admin');
      expect(_share(tester, 'note-seen-fill:n2'), 0.25);
      expect(_share(tester, 'note-seen-fill:n1'), 0.5);
      expect(find.textContaining('Seen by 1 of 4'), findsOneWidget, reason: 'the words say it, as they did');
      expect(find.ancestor(of: _key('notes-list'), matching: find.byType(GrowIn)), findsOneWidget);

      await tester.tap(_key('note-seen:n1'));
      await tester.pumpAndSettle();
      expect(_key('note-who'), findsOneWidget);
    });

    testWidgets('the band grows to its length once, as the screen opens, and takes no room doing it', (tester) async {
      final t = await terminal(tester);
      t.hub.shiftNotes = [
        note('n1', '86 the sea bass.', stays: true, seenBy: ['s3', 's1']),
      ];
      tester.view.physicalSize = _phone;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme,
          home: ShiftNotesScreen(api: t.api, device: 't1', staff: t.session.staff, token: 'tok-admin'),
        ),
      );
      await tester.pump(); // the hub's answer
      await tester.pump();
      expect(_key('note-seen-fill:n1'), findsOneWidget);
      final grown = GrowIn.of(tester.element(_key('note-seen-fill:n1')));
      final card = tester.getRect(_key('note:n1'));
      expect(grown.value, lessThan(1), reason: 'on its way');
      await tester.pumpAndSettle();
      expect(grown.value, 1);
      expect(tester.getRect(_key('note:n1')), card, reason: 'the note stood where it stands');
    });

    testWidgets("a contest's board: each row is tinted as far as its figure is of the first one's", (tester) async {
      await pumpContests(tester, token: 'tok-admin', hub: maiTais);
      expect(_share(tester, 'contest-fill:mai-tai-month:s2'), 1);
      expect(_share(tester, 'contest-fill:mai-tai-month:s1'), closeTo(14 / 18, 1e-9));
      expect(_share(tester, 'contest-fill:mai-tai-month:s6'), 0, reason: 'nothing of hers counts yet');
      expect(find.ancestor(of: _key('contests-list'), matching: find.byType(GrowIn)), findsOneWidget);
      // the tint is the row's own ground: it takes no room, and every row is as wide and as tall as the next
      final first = tester.getSize(_key('contest-fill:mai-tai-month:s2'));
      expect(tester.getSize(_key('contest-fill:mai-tai-month:s1')), first);
      expect(tester.getSize(_key('contest-fill:mai-tai-month:s6')), first);
      expect(find.byType(MeterBar), findsNothing, reason: 'not a second bar under the words');
    });

    testWidgets('a contest on sales goes by the money', (tester) async {
      await pumpContests(tester, token: 'tok-admin', hub: mondaySales);
      expect(_share(tester, 'contest-fill:monday-night:s1'), 1);
      expect(_share(tester, 'contest-fill:monday-night:s2'), closeTo(650 / 5210, 1e-9));
    });

    testWidgets('a board that is over is tinted in grey, one that runs in the colour of the theme', (tester) async {
      Color tint(String staff) => tester.widget<MeterFill>(_key('contest-fill:mai-tai-month:$staff')).color;
      // (a contest long over: its board is added up when somebody asks for it)
      await pumpContests(
        tester,
        token: 'tok-admin',
        hub: (hub) => maiTais(hub, first: '2026-10-01', last: '2026-10-31'),
      );
      final scheme = Theme.of(tester.element(_key('contests-list'))).colorScheme;
      await tester.tap(_key('contest-show:mai-tai-month'));
      await tester.pumpAndSettle();
      expect(tint('s2').withValues(alpha: 1), scheme.onSurface);

      await tester.pumpWidget(const SizedBox());
      await pumpContests(tester, token: 'tok-admin', hub: maiTais);
      expect(tint('s2').withValues(alpha: 1), scheme.primary);
      expect(tint('s2').a, lessThan(0.3), reason: 'thin: the words on it read as they did');
    });
  });

  group('how a contest stands is a tag', () {
    Color? ground(WidgetTester tester, String id) {
      final tag = tester.widget<Container>(
        find.ancestor(of: _key('contest-state:$id'), matching: find.byType(Container)).first,
      );
      return (tag.decoration as BoxDecoration?)?.color;
    }

    testWidgets('lit while it runs, plain before and after, at the end of the name\'s line', (tester) async {
      await pumpContests(
        tester,
        token: 'tok-admin',
        size: _tablet, // (the letters of a test are wide: on a phone these two would not share a line)
        hub: (hub) {
          maiTais(hub);
          hub.contests!.add(Hub.contest('weekend', 'Weekend', first: '2026-11-20', last: '2026-11-22'));
          hub.contests!.add(Hub.contest('last-week', 'Last week', first: '2026-11-02', last: '2026-11-08'));
        },
      );
      final scheme = Theme.of(tester.element(_key('contests-list'))).colorScheme;
      expect(tester.widget<Text>(_key('contest-state:mai-tai-month')).data, '14 days left');
      expect(ground(tester, 'mai-tai-month'), scheme.primaryContainer);
      expect(ground(tester, 'weekend'), scheme.surfaceContainerHighest);
      expect(ground(tester, 'last-week'), scheme.surfaceContainerHighest);
      // on the name's line, at its end
      final name = tester.getRect(find.text('Mai Tai month'));
      final tag = tester.getRect(_key('contest-state:mai-tai-month'));
      expect(tag.center.dy, closeTo(name.center.dy, 2));
      expect(tag.left, greaterThan(name.right));
    });

    testWidgets('where the name leaves it no room the tag goes under the name, and nothing runs off', (tester) async {
      await pumpContests(
        tester,
        size: const Size(320, 700),
        textScale: 1.6,
        hub: (hub) => hub.contests = [
          Hub.contest('long', 'The most Mai Tai sold in the whole month of November', last: '2026-11-30'),
        ],
      );
      expect(tester.takeException(), isNull);
      final name = tester.getRect(find.text('The most Mai Tai sold in the whole month of November'));
      final tag = tester.getRect(_key('contest-state:long'));
      expect(tag.top, greaterThanOrEqualTo(name.bottom));
      expect(tag.right, lessThanOrEqualTo(320));
    });
  });

  group("the manager's log is a card for each day", () {
    testWidgets('a day\'s name heads its card, and what was written that day stands in it', (tester) async {
      final t = await terminal(tester);
      t.hub.logbook = fiveEntries();
      await pumpLog(tester, t, size: tall);
      for (final (day, entries) in [
        ('2026-11-16', ['e5', 'e4']),
        ('2026-11-15', ['e3']),
        ('2026-11-14', ['e2']),
        ('2026-11-12', ['e1']),
      ]) {
        final card = _key('log-card:$day');
        expect(card, findsOneWidget, reason: day);
        expect(tester.widget(card), isA<Card>());
        expect(find.descendant(of: card, matching: _key('log-day:$day')), findsOneWidget);
        for (final id in entries) {
          expect(
            find.descendant(of: card, matching: _key('log:$id')),
            findsOneWidget,
            reason: id,
          );
          expect(
            tester.getTopLeft(_key('log:$id')).dy,
            greaterThan(tester.getTopLeft(_key('log-day:$day')).dy),
            reason: 'under the day\'s name',
          );
        }
      }
      expect(find.byType(Card), findsNWidgets(4));
      expect(find.descendant(of: _key('log-card:2026-11-16'), matching: find.byType(Divider)), findsOneWidget);
      expect(find.descendant(of: _key('log-card:2026-11-15'), matching: find.byType(Divider)), findsNothing);
    });

    testWidgets('an older page that goes on in the same day goes on in the same card', (tester) async {
      final t = await terminal(tester);
      t.hub.logbook = [
        entry('e3', 'staff', 'Third.', ms(15), '2026-11-16'),
        entry('e2', 'staff', 'Second.', ms(14), '2026-11-16'),
        entry('e1', 'staff', 'First.', ms(13), '2026-11-16'),
      ];
      t.hub.logPage = 2;
      await pumpLog(tester, t, size: tall);
      expect(find.byType(Card), findsOneWidget);
      expect(_key('log:e1'), findsNothing);
      await tester.tap(_key('log-older'));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      expect(find.descendant(of: _key('log-card:2026-11-16'), matching: _key('log:e1')), findsOneWidget);
    });
  });

  group('a paper comes out of its printer in the print log, too', () {
    testWidgets('the paper of a print comes down out of the slot as the hub gives it, and then stands', (tester) async {
      await prints.pumpLog(tester);
      await tester.tap(_key('print-row:t2'));
      await tester.pump();
      var highest = 0.0;
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final fed = tester.allRenderObjects.whereType<RenderPaperFed>().toSet();
        if (fed.isNotEmpty && fed.single.raised > highest) highest = fed.single.raised;
      }
      expect(highest, greaterThan(20), reason: 'it was drawn above its place on its way');
      await tester.pumpAndSettle();
      expect(tester.allRenderObjects.whereType<RenderPaperFed>().toSet().single.raised, 0);
      expect(find.ancestor(of: _key('paper:t2'), matching: find.byType(PaperFeed)), findsOneWidget);
      expect(_key('paper-slot'), findsOneWidget);
    });

    test('the paper of a print is fed, and feeds again when it printed at another printer since', () {
      final log = File('lib/screens/print_log_screen.dart').readAsStringSync();
      expect(log, contains('PaperFeed('));
      expect(log, contains('feed: PaperShelf.keyOf(widget.entry)'));
    });
  });
}
