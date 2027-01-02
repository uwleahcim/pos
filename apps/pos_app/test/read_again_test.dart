import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/logbook_screen.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/shift_notes_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'back_by_itself_test.dart' show findTheHub, loseTheHub, moments, shows;
import 'every_look.dart';
import 'hub.dart';
import 'pin_no_hub_test.dart' show deviceLetters;
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;
import 'shift_notes_test.dart' show fiveEntries, note;
import 'why_not_read_test.dart' show Hubs, answer, written;

/// A page of the back office is read as it opens and when somebody presses **Read again**. When that comes to
/// nothing, what was read stays up and the bar says why (docs/one-look.md, "What is on the screen stays when it
/// cannot be read again"), and the page is read by itself once a hub gives it.
///
/// Tried on 2026-12-27: thirteen pages took their report down and put "could not be read" in its place, so a press
/// on a bad stretch of Wi-Fi cost the reader the page; and the menu editor said nothing at all of a Reload that
/// failed.
void main() {
  setUpAll(deviceLetters); // a bar says less where it has little room, and a test's own letters are twice as wide

  const pages = [
    'the time clock',
    'points by hand',
    'prices ahead',
    'price changes',
    'Sales',
    'Dishes sold',
    'Kitchen times',
    'Suggestions',
    'Guests',
    'Who paid',
    'the day report',
    'voids and comps',
    "a check's history",
    'the menu editor',
    // (these two did so before)
    'Today',
    'online orders',
  ];

  Scene page(String name) => scenes.firstWhere((scene) => scene.name == name);
  final again = find.byIcon(Icons.refresh).hitTestable();

  BarTitle title(WidgetTester tester) => tester.widget<BarTitle>(find.byType(BarTitle));
  Color? bar(WidgetTester tester) => tester.widget<AppBar>(find.byType(AppBar).first).backgroundColor;

  /// A terminal with [scene] on its screen, read from a hub that has everything.
  Future<(Terminal, Slow)> open(WidgetTester tester, Scene scene) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (t, slow) = await slowTerminal(tester, (_) => false);
    await shows(tester, scene, t);
    return (t, slow);
  }

  /// What the bar says under its title, where it has such a line.
  String? underTitle(WidgetTester tester) => find.byType(BarTitle).evaluate().isEmpty ? null : title(tester).note;

  /// What stood on the page [before] and is gone. (Today's line says when its figures are from, and then whether it
  /// reads again by itself; the menu's revision gives its line in the bar to why it was not read again.)
  List<String> gone(WidgetTester tester, List<String> before) {
    final now = written(tester);
    return [
      for (final words in before)
        if (!words.startsWith('revision ') &&
            !now.any((said) => said.startsWith(words.startsWith('As of ') ? words.split('. ').first : words)))
          words,
    ];
  }

  for (final (hub, name, why) in [
    (Hubs.away, 'no hub answers', hubAway),
    (Hubs.failing, 'the hub fails on it', hubFailed),
    (Hubs.refusing, 'the hub will not give it', 'The database is busy.'),
  ]) {
    testWidgets('read again while $name: what was read stays up, and the bar says why', (tester) async {
      final lost = <String, List<String>>{}, said = <String, String?>{};
      for (final name in pages) {
        final (_, slow) = await open(tester, page(name));
        expect(again, findsOneWidget, reason: name);
        final before = written(tester);
        slow
          ..away = ((_) => hub == Hubs.away)
          ..refuse = ((url) => answer(hub, url));
        await tester.tap(again);
        await moments(tester, const Duration(seconds: 5));
        if (gone(tester, before) case final words when words.isNotEmpty) lost[name] = words;
        if (find.byType(NotRead).evaluate().isNotEmpty) (lost[name] ??= []).add('(and a page that was not read)');
        said[name] = underTitle(tester);
        if (bar(tester) != PosTheme.light().colorScheme.errorContainer) said[name] = '${said[name]} (no colour)';
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
      }
      expect(lost, isEmpty);
      expect(said, {
        for (final name in pages)
          name: switch (name) {
            'Today' => '${firstOf(why)}: figures of 9:00 PM',
            _ => why == hubAway ? awayWords : why,
          },
      });
    });
  }

  testWidgets('and it is read by itself once a hub answers again, and the bar is as it was', (tester) async {
    final left = <String, String?>{};
    for (final name in pages) {
      final (t, slow) = await open(tester, page(name));
      final (before, usual) = (written(tester), underTitle(tester));
      await loseTheHub(t, slow);
      await tester.tap(again);
      await moments(tester, const Duration(seconds: 5));
      expect(underTitle(tester), isNot(usual), reason: name);
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 3));
      if (underTitle(tester) != usual) left[name] = underTitle(tester);
      if (gone(tester, before).firstOrNull case final words?) left[name] = words;
      if (bar(tester) != null) left[name] = '${left[name]} (in colour)';
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(left, isEmpty);
  });

  // Nothing is up that the bar could speak for.
  testWidgets('a page that could not be read at all says so in its middle, and its bar is as it always is', (
    tester,
  ) async {
    final twice = <String, String?>{};
    for (final name in [...pages, 'the waste log', 'notes for the shift', "the manager's log"]) {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (url) => answer(Hubs.failing, url);
      await shows(tester, page(name), t);
      expect(find.byType(NotRead), findsOneWidget, reason: name);
      if (underTitle(tester) == hubFailed || bar(tester) != null) twice[name] = underTitle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(twice, isEmpty);
  });

  // An outage nobody noticed on this page: it moves under the reader only when somebody asks for it.
  testWidgets('a page that nobody asked for again is not read by itself when a hub is back', (tester) async {
    final (t, slow) = await open(tester, page('Sales'));
    expect(t.hub.salesAsks, hasLength(1));
    await loseTheHub(t, slow);
    await moments(tester, const Duration(seconds: 5));
    expect((title(tester).note, bar(tester)), (null, null));
    await findTheHub(t, slow);
    await moments(tester, const Duration(seconds: 5));
    expect(t.hub.salesAsks, hasLength(1));
    await stop(tester);
  });

  // The hub was there all along: the page is asked for once more, as a place that was never filled is.
  testWidgets('each answer of a page that was lost on its way is asked for again by itself', (tester) async {
    final left = <String, String?>{}, silent = {...pages};
    for (final name in pages) {
      final (_, slow) = await open(tester, page(name));
      final usual = underTitle(tester), asked = <String>{};
      slow
        ..how = 'Connection closed before full header was received'
        ..on = ((url) => !asked.add(url.path) && false);
      await tester.tap(again);
      await moments(tester, const Duration(seconds: 1));
      expect(asked, isNotEmpty, reason: name);
      slow.on = (_) => false;
      for (final path in asked) {
        var cut = false;
        slow.away = (url) => !cut && url.path == path && (cut = true);
        await tester.tap(again);
        await moments(tester, const Duration(seconds: 1));
        if (underTitle(tester) != usual) silent.remove(name);
        await moments(tester, const Duration(seconds: 2));
        if (underTitle(tester) != usual || bar(tester) != null) left['$name, $path'] = underTitle(tester);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(left, isEmpty);
    expect(silent, isEmpty, reason: 'its bar said so meanwhile');
  });

  testWidgets('two seconds later, and no sooner', (tester) async {
    final (_, slow) = await open(tester, page('Sales'));
    slow
      ..how = 'Connection closed before full header was received'
      ..away = (url) => url.path == '/reports/sales';
    await tester.tap(again);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(title(tester).note, isNotNull);
    slow.away = (_) => false;
    await tester.pump(const Duration(milliseconds: 1800));
    expect(title(tester).note, isNotNull);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(title(tester).note, isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets("the manager's hour is over: the page stays to be read, and the bar says where to type the PIN", (
    tester,
  ) async {
    for (final name in ['Sales', 'the time clock', 'the day report']) {
      final (_, slow) = await open(tester, page(name));
      final before = written(tester);
      slow.refuse = (url) => answer(Hubs.hourOver, url);
      await tester.tap(again);
      await moments(tester, const Duration(seconds: 2));
      expect(gone(tester, before), isEmpty, reason: name);
      expect(title(tester).note, "The manager's hour here is over: go back and open Location again.", reason: name);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
  });

  testWidgets('the menu editor on a phone says why in the line of the revision', (tester) async {
    final (t, slow) = await open(tester, page('the menu editor'));
    tester.view.physicalSize = phone.size;
    await tester.pumpAndSettle();
    Text line() => tester.widget<Text>(find.byKey(const ValueKey('menu-revision')));
    final was = (line().data, tester.getTopLeft(find.text('Menu editor')));
    expect(was.$1, startsWith('revision '));
    slow.refuse = (url) => answer(Hubs.failing, url);
    await tester.tap(again);
    await moments(tester, const Duration(seconds: 3));
    // (four buttons leave a phone's bar the room for these words and no more)
    expect((line().data, line().style!.color), ('The hub failed', PosTheme.light().colorScheme.onErrorContainer));
    expect(tester.getTopLeft(find.text('Menu editor')), was.$2, reason: 'nothing in the bar moves for it');
    slow.refuse = (_) => null;
    await tester.tap(again);
    await moments(tester, const Duration(seconds: 3));
    expect(line().data, was.$1);
    await stop(tester);
  });

  // A menu read by itself would take what was typed with it.
  testWidgets('the menu editor with something typed keeps it when the hub is back, and the bar is as it was', (
    tester,
  ) async {
    final (t, slow) = await open(tester, page('the menu editor'));
    await loseTheHub(t, slow);
    await tester.tap(again);
    await moments(tester, const Duration(seconds: 3));
    expect(title(tester).note, awayWords);
    await tester.tap(find.text('Chicken Wings'));
    await moments(tester, const Duration(seconds: 1));
    await tester.enterText(find.byKey(const ValueKey('WINGS:6pc/price')), '10.25');
    await moments(tester, const Duration(seconds: 1));
    expect(find.text('Save 1'), findsOneWidget);
    final asked = t.hub.adminMenuAsks;
    await findTheHub(t, slow);
    await moments(tester, const Duration(seconds: 3));
    expect((title(tester).note, bar(tester)), ('revision 7', null));
    expect((find.text('Save 1').evaluate().length, t.hub.adminMenuAsks), (1, asked));
    await stop(tester);
  });

  group('The waste log, which has no such button,', () {
    // (the scene is the empty log of an evening on which nothing was thrown away)
    final log = Scene(
      'the waste log',
      page('the waste log').screen,
      fill: (hub) => hub.waste = [hub.wasteEntry('w1', 'Chicken Wings', 2, 'Dropped', each: '8.95')],
    );

    testWidgets('is read again after an entry and by a pull at the list: the entries stay, and the bar says why', (
      tester,
    ) async {
      final (t, slow) = await open(tester, log);
      await tester.tap(find.text('Entries'));
      await moments(tester, const Duration(seconds: 1));
      final before = written(tester);
      expect(before, contains('Chicken Wings'));
      await loseTheHub(t, slow);
      await tester.fling(find.byKey(const ValueKey('waste-list')), const Offset(0, 400), 1000);
      await moments(tester, const Duration(seconds: 5));
      expect(gone(tester, before), isEmpty);
      expect((title(tester).note, bar(tester)), (awayWords, PosTheme.light().colorScheme.errorContainer));
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 3));
      expect((title(tester).note, bar(tester)), (null, null));
      await stop(tester);
    });

    testWidgets('and so do its totals, after an entry was struck out', (tester) async {
      final (_, slow) = await open(tester, log);
      final before = written(tester);
      expect(before, contains('Chicken Wings'));
      await tester.tap(find.text('Entries'));
      await moments(tester, const Duration(seconds: 1));
      slow.refuse = (url) => url.path == '/reports/waste' ? answer(Hubs.failing, url) : null;
      await tester.tap(find.byKey(const ValueKey('waste-strike:w1')));
      await moments(tester, const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('waste-strike-yes')));
      await moments(tester, const Duration(seconds: 2));
      expect(title(tester).note, isNull, reason: 'the entries were read again');
      await tester.tap(find.text('Totals'));
      await moments(tester, const Duration(seconds: 1));
      expect(gone(tester, before), isEmpty);
      expect((title(tester).note, bar(tester)), (hubFailed, PosTheme.light().colorScheme.errorContainer));
      await stop(tester);
    });

    testWidgets('which are asked for once more by themselves where that answer was lost', (tester) async {
      final (_, slow) = await open(tester, log);
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (url) => url.path == '/reports/waste';
      await tester.tap(find.text('Entries'));
      await moments(tester, const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('waste-strike:w1')));
      await moments(tester, const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('waste-strike-yes')));
      await moments(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Totals'));
      await moments(tester, const Duration(seconds: 1));
      expect(title(tester).note, awayWords);
      slow.away = (_) => false;
      await moments(tester, const Duration(seconds: 2));
      expect((title(tester).note, bar(tester)), (null, null));
      await stop(tester);
    });
  });

  group('The notes for the shift, which are read again after a change,', () {
    Scene board({String? token = adminToken}) => Scene(
      'the notes',
      (t) => ShiftNotesScreen(api: t.api, device: 't1', staff: t.session.staff, token: token, now: theNight),
      fill: (hub) => hub.shiftNotes = [note('n1', 'Out tonight: lobster.'), note('n2', 'Table 4 wobbles.')],
    );
    final lobster = find.text('Out tonight: lobster.');

    testWidgets('stay where they were when that read comes to nothing, and the bar says why', (tester) async {
      final (_, slow) = await open(tester, board());
      final before = tester.getRect(lobster);
      slow.refuse = (url) => url.path == '/notes/board' ? answer(Hubs.failing, url) : null;
      await tester.tap(find.byKey(const ValueKey('note-down:n2')));
      await moments(tester, const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('note-down-sure')));
      await moments(tester, const Duration(seconds: 2));
      expect(tester.getRect(lobster), before, reason: 'a line over the notes moved them down');
      expect((title(tester).note, bar(tester)), (hubFailed, PosTheme.light().colorScheme.errorContainer));
      await stop(tester);
    });

    testWidgets('and the bar goes on saying it while they are read once more', (tester) async {
      final (_, slow) = await open(tester, board());
      Future<void> takeDown() async {
        await tester.tap(find.byKey(const ValueKey('note-down:n2')));
        await moments(tester, const Duration(seconds: 1));
        await tester.tap(find.byKey(const ValueKey('note-down-sure')));
        await moments(tester, const Duration(seconds: 1));
      }

      slow.refuse = (url) => url.path == '/notes/board' ? answer(Hubs.failing, url) : null;
      await takeDown();
      expect(title(tester).note, hubFailed);
      slow
        ..on = ((url) => url.path == '/notes/board')
        ..hold();
      await takeDown();
      expect((title(tester).note, bar(tester)), (hubFailed, PosTheme.light().colorScheme.errorContainer));
      slow
        ..refuse = ((_) => null)
        ..answer();
      await moments(tester, const Duration(seconds: 1));
      expect((title(tester).note, bar(tester)), (null, null));
      await stop(tester);
    });

    testWidgets('and are read by themselves once a hub answers', (tester) async {
      final (t, slow) = await open(tester, board());
      await tester.tap(find.byKey(const ValueKey('note-down:n2')));
      await moments(tester, const Duration(seconds: 1));
      await loseTheHub(t, slow);
      await tester.tap(find.byKey(const ValueKey('note-down-sure')));
      await moments(tester, const Duration(seconds: 6));
      expect((title(tester).note, bar(tester)), (awayWords, PosTheme.light().colorScheme.errorContainer));
      t.hub.shiftNotes!.add(note('n3', 'Written at the bar.'));
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 3));
      expect((title(tester).note, bar(tester)), (null, null));
      expect(find.text('Written at the bar.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('and two seconds after a read that was lost on its way', (tester) async {
      final (_, slow) = await open(tester, board());
      var cut = false;
      await tester.tap(find.byKey(const ValueKey('note-down:n2')));
      await moments(tester, const Duration(seconds: 1));
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (url) => !cut && url.path == '/notes/board' && (cut = true);
      await tester.tap(find.byKey(const ValueKey('note-down-sure')));
      await moments(tester, const Duration(seconds: 1));
      expect((title(tester).note, bar(tester)), (awayWords, PosTheme.light().colorScheme.errorContainer));
      await moments(tester, const Duration(seconds: 2));
      expect((title(tester).note, bar(tester)), (null, null));
      await stop(tester);
    });

    testWidgets('and a manager whose PIN was right and who got no board has a button that reads it', (tester) async {
      final (_, slow) = await open(tester, board(token: null));
      slow.refuse = (url) => url.path == '/notes/board' ? answer(Hubs.failing, url) : null;
      await tester.tap(find.byKey(const ValueKey('notes-unlock')));
      await moments(tester, const Duration(seconds: 1));
      await tester.enterText(find.byType(TextField), '9999');
      await moments(tester, const Duration(seconds: 2));
      expect((title(tester).note, lobster.evaluate().length), (hubFailed, 1));
      expect(find.byKey(const ValueKey('note-write')), findsNothing);
      slow.refuse = (_) => null;
      await tester.tap(find.byKey(const ValueKey('notes-unlock')));
      await moments(tester, const Duration(seconds: 1));
      expect(find.byType(TextField), findsNothing, reason: 'the PIN was typed: it is not asked for again');
      expect(find.byKey(const ValueKey('note-write')), findsOneWidget);
      expect((title(tester).note, bar(tester)), (null, null));
      await stop(tester);
    });
  });

  final log = Scene(
    'the log',
    (t) => LogbookScreen(api: t.api, token: adminToken, device: 't1', now: theNight),
    fill: (hub) => hub.logbook = fiveEntries(),
  );
  final entries = find.byWidgetPredicate((widget) => '${widget.key}'.startsWith("[<'log:"));

  // It is read again when somebody looks for a word, or picks a subject, and stayed under the bar's words after that.
  testWidgets("the manager's log goes on with the word looked for once a hub answers", (tester) async {
    final (t, slow) = await open(tester, log);
    final all = entries.evaluate().length;
    await loseTheHub(t, slow);
    await tester.enterText(find.byKey(const ValueKey('log-find')), 'cool');
    await moments(tester, const Duration(seconds: 5));
    expect((title(tester).note, bar(tester)), (awayWords, PosTheme.light().colorScheme.errorContainer));
    slow
      ..on = ((url) => url.path == '/logbook')
      ..hold();
    await tester.enterText(find.byKey(const ValueKey('log-find')), 'cooler');
    await moments(tester, const Duration(seconds: 1));
    expect(title(tester).note, awayWords, reason: 'it is off and on again with every word of a search');
    slow.answer();
    await findTheHub(t, slow);
    await moments(tester, const Duration(seconds: 3));
    expect((title(tester).note, bar(tester)), (null, null));
    expect(entries.evaluate().length, lessThan(all));
    await stop(tester);
  });

  testWidgets('and two seconds after a search that was lost on its way', (tester) async {
    final (_, slow) = await open(tester, log);
    final all = entries.evaluate().length;
    var cut = false;
    slow
      ..how = 'Connection closed before full header was received'
      ..away = (url) => !cut && url.path == '/logbook' && (cut = true);
    await tester.enterText(find.byKey(const ValueKey('log-find')), 'cooler');
    await moments(tester, const Duration(seconds: 1));
    expect((title(tester).note, bar(tester)), (awayWords, PosTheme.light().colorScheme.errorContainer));
    await moments(tester, const Duration(seconds: 2));
    expect((title(tester).note, bar(tester)), (null, null));
    expect(entries.evaluate().length, lessThan(all));
    await stop(tester);
  });

  // Other days are another page: the figures of these must not stand under the name of those.
  testWidgets('other days that could not be read say so in the middle, with the figures gone', (tester) async {
    final (_, slow) = await open(tester, page('Sales'));
    slow.away = (_) => true;
    await tester.tap(find.byKey(const ValueKey('sales:yesterday')));
    await moments(tester, const Duration(seconds: 5));
    expect(
      tester.widget<NotRead>(find.byType(NotRead)).words,
      'The sales report could not be read. The hub is not answering.',
    );
    expect(title(tester).note, isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  test('no page draws that button by itself', () {
    final own = [
      for (final file in Directory('lib/screens').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains(RegExp("tooltip: '(Read again|Reload)'")))
          file.path,
    ];
    // (Today's gives way to "Type a PIN"; Online orders is read by itself, and its button is there all the same;
    // and the menu editor's is one of four)
    expect(own..sort(), [
      'lib/screens/menu_editor/view.dart',
      'lib/screens/online_orders_screen.dart',
      'lib/screens/today_screen.dart',
    ]);
  });
}
