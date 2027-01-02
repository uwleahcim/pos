import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/contests_screen.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/one_line.dart';
import 'package:pos_app/screens/print_log_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'contests_test.dart' show maiTais;
import 'hub.dart';
import 'print_log_test.dart' as prints show evening, now;
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;
import 'shift_notes_test.dart' as notes show fiveEntries, pumpLog;

/// Trouble with the hub is said in the top bar (docs/nothing-shifts.md): the bar turns the colour of
/// trouble and one small line under its title says it. Three screens still said it in a line of their own
/// that came in over the list (the manager's log, Contests) or at its foot (the print log) when a read
/// failed with the list on the screen, and went when the next one did not: everything under it moved by
/// its height each time, and on the manager's log that was while a search was being typed.

Finder key(String name) => find.byKey(ValueKey(name));

/// The line under the bar's title, as it reads; null while there is none.
String? note(WidgetTester tester, String name) {
  final line = find.descendant(of: find.byType(AppBar), matching: key(name));
  return line.evaluate().isEmpty ? null : tester.widget<Text>(line).data;
}

Color? barColor(WidgetTester tester) => tester.widget<AppBar>(find.byType(AppBar)).backgroundColor;

Color troubleColor(WidgetTester tester) => Theme.of(tester.element(find.byType(AppBar))).colorScheme.errorContainer;

/// Where the things keyed [names] stand, and the bar's title.
Map<String, Rect> places(WidgetTester tester, String title, List<String> names) => {
  title: tester.getRect(find.descendant(of: find.byType(AppBar), matching: find.text(title))),
  for (final name in names) name: tester.getRect(key(name)),
};

Future<void> typeToFind(WidgetTester tester, String words) async {
  await tester.enterText(key('log-find'), words);
  await tester.pump(const Duration(milliseconds: 400)); // the typing stopped
}

/// Set, the hub keeps its answer about the contests until this is done.
Completer<void>? contestsHeld;

/// Contests for Amy on a hub with a live feed, as a phone has them.
Future<(Hub, LiveHub, PosApi)> pumpLiveContests(WidgetTester tester, {String? token}) async {
  contestsHeld = null;
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final hub = Hub();
  maiTais(hub);
  final live = LiveHub(hub);
  final api = PosApi(
    settings,
    client: MockClient.streaming((request, body) async {
      if (request.url.path == '/contests') await contestsHeld?.future;
      return live.handle(request, body);
    }),
  );
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.live.start();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => HubLink(api: api, child: child!), // (as it stands around the whole app)
      home: ContestsScreen(
        api: api,
        device: 't1',
        staff: token == null ? const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin') : null,
        token: token,
        now: () => DateTime(2026, 11, 16, 16, 2),
      ),
    ),
  );
  await tester.pumpAndSettle();
  live.hello();
  live.beats();
  await tester.pumpAndSettle();
  return (hub, live, api);
}

/// Something was rung in somewhere: the boards are read again, ten seconds after the last read at the least.
Future<void> rungIn(WidgetTester tester, LiveHub live, PosApi api) async {
  if (!api.live.isLive) {
    // The feed went with the hub. The home screen under this one goes on asking, finds the hub again, and
    // the feed is opened anew.
    unawaited(api.myContests('s1').then<void>((_) {}, onError: (Object _) {}));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    live.hello();
    await tester.pump();
  }
  live.changed(orders: ['o1']);
  await tester.pump();
  await tester.pump(const Duration(seconds: 11));
  await tester.pumpAndSettle();
}

/// The print log of an evening on a hub that can be made slow, away, or to refuse.
Future<(Terminal, Slow)> pumpPrints(WidgetTester tester, {Size size = const Size(1000, 3000)}) async {
  final (t, slow) = await slowTerminal(tester, (url) => url.path.contains('print'));
  tester.view.physicalSize = size;
  prints.evening(t.hub);
  await tester.pumpWidget(
    MaterialApp(
      // (the app's own look: what a box says on its edge takes no room on an outlined box)
      theme: PosTheme.light(),
      home: PrintLogScreen(api: t.api, token: 'tok-admin', now: prints.now),
    ),
  );
  await tester.pumpAndSettle();
  return (t, slow);
}

/// The log is read again every few seconds while it is open.
Future<void> readAgain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  group('the words', () {
    test('what a hub refused is cut at its first colon or full stop for a narrow bar', () {
      expect(
        firstOf("The manager's hour here is over: go back and open Location again."),
        "The manager's hour here is over",
      );
      expect(
        firstOf('The manager sign-in has run out. Go back and open the printers again.'),
        'The manager sign-in has run out',
      );
      expect(firstOf('Only a manager reads the print log.'), 'Only a manager reads the print log');
      expect(firstOf('Not now'), 'Not now');
      // a stop inside a figure or a time ends nothing
      expect(firstOf('Refused at 19:05 for 4.50'), 'Refused at 19:05 for 4.50');
    });

    test('every trouble has shorter words for a narrow bar, the longest first', () {
      expect(brieferOf(hubAway), ['The hub is not answering', 'No hub answers', 'No hub']);
      expect(brieferOf(awayWords), brieferOf(hubAway));
      expect(brieferOf(hubFailed), ['Something went wrong on the hub', 'The hub failed', 'Not read']);
      expect(brieferOf("The manager's hour here is over: go back and open Location again."), [
        "The manager's hour here is over",
        "The PIN's hour is over",
        'Sign in',
      ]);
      expect(brieferOf('The hour of this PIN is over.').skip(1), ["The PIN's hour is over", 'Sign in']);
      expect(brieferOf('This hub is older than the sales report. Update the hub to see it here.'), [
        'This hub is older than the sales report',
        'This hub is older',
        'Old hub',
      ]);
    });

    test('that no hub answers is said as every list says it; a refusal in its own words', () {
      final away = failedTitle('Print log', hubAway, noteKey: const ValueKey('n'));
      expect(away.note, awayWords);
      expect(away.briefer, awayBriefer);
      expect(away.noteKey, const ValueKey('n'));
      final refused = failedTitle('Print log', 'Only a manager reads the print log. Ask one.');
      expect(refused.note, 'Only a manager reads the print log. Ask one.');
      expect(refused.briefer, ['Only a manager reads the print log', 'May be behind', 'Not read']);
      final fine = failedTitle('Print log', null);
      expect(fine.note, isNull);
      expect(fine.briefer, isEmpty);
      expect((fine.title as OneLine).words, 'Print log');
    });
  });

  group("The manager's log", () {
    const stays = ['log-find', 'log-of:all', 'log-told', 'log:e5', 'log:e2', 'log-write'];

    /// The log of five entries with "cooler" searched for, which two of them hold.
    Future<(Terminal, Slow)> searched(WidgetTester tester, {Size size = const Size(390, 844)}) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path.startsWith('/logbook'));
      t.hub.logbook = notes.fiveEntries();
      await notes.pumpLog(tester, t, size: size);
      await typeToFind(tester, 'cooler');
      await tester.pumpAndSettle();
      expect(key('log:e4'), findsNothing);
      return (t, slow);
    }

    testWidgets('a search the hub does not answer is said in the bar: no line comes in over the entries', (
      tester,
    ) async {
      final (_, slow) = await searched(tester);
      expect(note(tester, 'log-error'), isNull);
      expect(barColor(tester), isNull);
      final before = places(tester, "Manager's log", stays);

      slow.away = (_) => true;
      await typeToFind(tester, 'cooler fan');
      await tester.pumpAndSettle();
      // (a phone's bar has room for the shorter words)
      expect(note(tester, 'log-error'), awayBriefer.first);
      expect(key('log-error'), findsOneWidget, reason: 'said once, in the bar');
      expect(barColor(tester), troubleColor(tester));
      expect(places(tester, "Manager's log", stays), before);

      // the hub is back: the next search is answered, and the bar is as it was
      slow.away = (_) => false;
      await typeToFind(tester, 'cooler');
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), isNull);
      expect(barColor(tester), isNull);
      expect(places(tester, "Manager's log", stays), before);
    });

    testWidgets('a tablet\'s bar says it in full, as every list does', (tester) async {
      final (_, slow) = await searched(tester, size: const Size(1100, 800));
      slow.away = (_) => true;
      await typeToFind(tester, 'cooler fan');
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), awayWords);
    });

    testWidgets('the bar says it until the hub answers: not off and on again with each search', (tester) async {
      final (_, slow) = await searched(tester);
      slow.away = (_) => true;
      await typeToFind(tester, 'cooler fan');
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), awayBriefer.first);

      // typed on: the hub is asked again and has not said anything yet
      slow.hold();
      await typeToFind(tester, 'cooler fan belt');
      await tester.pump();
      expect(note(tester, 'log-error'), awayBriefer.first);
      expect(barColor(tester), troubleColor(tester));
      slow.away = (_) => false;
      slow.answer();
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), isNull);
      expect(barColor(tester), isNull);
    });

    testWidgets('what the hub refuses is said there too, in its own words, and moves nothing', (tester) async {
      final (_, slow) = await searched(tester, size: const Size(1100, 800));
      final before = places(tester, "Manager's log", stays);
      slow.refuse = (_) => turnedAway(403, 'Not now');
      await typeToFind(tester, 'cooler fan');
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), "The manager's hour here is over: go back and open Location again.");
      expect(barColor(tester), troubleColor(tester));
      expect(places(tester, "Manager's log", stays), before);

      // a phone's bar has room for what happened; what to do about it is the part that goes
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(note(tester, 'log-error'), "The manager's hour here is over");
      expect(tester.takeException(), isNull);
    });

    testWidgets('a log that was never read says so in its middle, with a way to try again', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path.startsWith('/logbook'));
      t.hub.logbook = notes.fiveEntries();
      slow.away = (_) => true;
      await notes.pumpLog(tester, t);
      expect(note(tester, 'log-error'), isNull, reason: 'the middle of the screen says it: the bar has nothing to add');
      expect(barColor(tester), isNull);
      expect(
        tester.widget<Text>(key('log-error')).data,
        "The manager's log could not be read. The hub is not answering.",
      );
      // asked again: the reading mark stands where the words were until the hub answers
      slow.hold();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(key('log-error'), findsNothing);
      slow.away = (_) => false;
      slow.answer();
      await tester.pumpAndSettle();
      expect(key('log:e5'), findsOneWidget);
      expect(key('log-error'), findsNothing);
    });
  });

  group('Contests', () {
    const stays = ['contest:mai-tai-month', 'contests-how'];

    testWidgets('boards that cannot be read again say so in the bar: the contests stay where they are', (tester) async {
      final (hub, live, api) = await pumpLiveContests(tester);
      expect(note(tester, 'contests-error'), isNull);
      expect(barColor(tester), isNull);
      final before = places(tester, 'Contests', stays);

      hub.down = true;
      await rungIn(tester, live, api);
      expect(note(tester, 'contests-error'), awayBriefer.first); // a phone's bar: the shorter words
      expect(key('contests-error'), findsOneWidget, reason: 'said once, in the bar');
      expect(barColor(tester), troubleColor(tester));
      expect(places(tester, 'Contests', stays), before);

      hub.down = false;
      await rungIn(tester, live, api);
      expect(note(tester, 'contests-error'), isNull);
      expect(barColor(tester), isNull);
      expect(places(tester, 'Contests', stays), before);

      await stop(tester);
      live.close();
      api.dispose();
      await tester.pump();
    });

    testWidgets('the bar says it until the boards are read again: not from the moment the hub is asked', (
      tester,
    ) async {
      final (hub, live, api) = await pumpLiveContests(tester);
      hub.down = true;
      await rungIn(tester, live, api);
      expect(note(tester, 'contests-error'), awayBriefer.first);

      // the hub is back and slow: the screen asks it, and it has not said anything yet
      hub.down = false;
      contestsHeld = Completer<void>();
      final asked = hub.contestAsks.length;
      unawaited(api.health().then<void>((_) {}, onError: (Object _) {}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1900));
      expect(note(tester, 'contests-error'), awayBriefer.first);
      expect(barColor(tester), troubleColor(tester));
      contestsHeld!.complete();
      contestsHeld = null;
      await tester.pumpAndSettle();
      expect(hub.contestAsks.length, asked + 1);
      expect(note(tester, 'contests-error'), isNull);
      expect(barColor(tester), isNull);

      await stop(tester);
      live.close();
      api.dispose();
      await tester.pump();
    });

    testWidgets("a manager's list of contests says it the same way, and stops when it is read again", (tester) async {
      final (hub, live, api) = await pumpLiveContests(tester, token: 'tok-admin');
      expect(key('contest:mai-tai-month'), findsOneWidget);
      expect(note(tester, 'contests-error'), isNull);
      final before = tester.getRect(key('contest:mai-tai-month'));

      hub.down = true;
      await rungIn(tester, live, api);
      expect(note(tester, 'contests-error'), awayBriefer.first);
      expect(barColor(tester), troubleColor(tester));
      expect(tester.getRect(key('contest:mai-tai-month')), before);

      hub.down = false;
      await rungIn(tester, live, api);
      expect(note(tester, 'contests-error'), isNull);
      expect(barColor(tester), isNull);
      expect(tester.getRect(key('contest:mai-tai-month')), before);

      await stop(tester);
      live.close();
      api.dispose();
      await tester.pump();
    });
  });

  group('a reading of the contests that is lost on its way, with the hub there', () {
    // Nothing tells of it again: the boards stood as they were until something else was rung in.
    for (final (who, token, path) in [
      ('what everybody sees', null, '/contests'),
      ("a manager's list", 'tok-admin', '/settings/contests'),
      ('the board of one contest', 'tok-admin', '/reports/contests/mai-tai-month'),
    ]) {
      testWidgets('is asked for again two seconds later: $who', (tester) async {
        final (hub, live, api) = await pumpLiveContests(tester, token: token);
        hub.contestBoards['mai-tai-month'] = [
          Hub.contestRow('s1', 'Amy', 1, count: 25, amount: '300.00'),
          Hub.contestRow('s2', 'Ben', 2, count: 18, amount: '216.00', role: 'bartender'),
        ];
        live.cut.add(path);
        live.changed(orders: ['o1']);
        await tester.pump();
        await tester.pump(const Duration(seconds: 10));
        await tester.pump(const Duration(milliseconds: 100));
        expect(live.cut, isEmpty, reason: 'it was read, and the answer lost');
        expect(find.textContaining('25'), findsNothing);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.textContaining('25'), findsWidgets);
        expect(note(tester, 'contests-error'), isNull);

        await stop(tester);
        live.close();
        api.dispose();
        await tester.pump();
      });
    }
  });

  group('The print log', () {
    const stays = ['print:t5', 'print:t1', 'log-end'];
    const wasSaid = 'The hub is not answering. This is the log as it was last read.';

    testWidgets('a log that cannot be read again says so in the bar: nothing comes in at the foot of the list', (
      tester,
    ) async {
      final (_, slow) = await pumpPrints(tester);
      expect(note(tester, 'log-behind'), isNull);
      expect(barColor(tester), isNull);
      final before = places(tester, 'Print log', stays);

      slow.away = (_) => true;
      await readAgain(tester);
      expect(note(tester, 'log-behind'), awayWords);
      expect(find.text(wasSaid), findsNothing);
      expect(barColor(tester), troubleColor(tester));
      expect(places(tester, 'Print log', stays), before);

      slow.away = (_) => false;
      await readAgain(tester);
      expect(note(tester, 'log-behind'), isNull);
      expect(barColor(tester), isNull);
      expect(places(tester, 'Print log', stays), before);
      await stop(tester);
    });

    testWidgets('a log that was never read says so in its middle: the bar has nothing to add', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path.contains('print'));
      prints.evening(t.hub);
      slow.away = (_) => true;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: PrintLogScreen(api: t.api, token: 'tok-admin', now: prints.now),
        ),
      );
      await tester.pumpAndSettle();
      expect(key('log-away'), findsOneWidget);
      expect(note(tester, 'log-behind'), isNull);
      expect(barColor(tester), isNull);
      await stop(tester);
    });

    testWidgets('a log the hub will not show any more says why in the bar', (tester) async {
      final (_, slow) = await pumpPrints(tester);
      final before = places(tester, 'Print log', stays);
      slow.refuse = (_) => turnedAway(401, 'Not now');
      await readAgain(tester);
      expect(note(tester, 'log-behind'), startsWith("The manager's hour here is over"));
      expect(barColor(tester), troubleColor(tester));
      expect(places(tester, 'Print log', stays), before);
      await stop(tester);
    });

    testWidgets('while the search box is the bar, the box says it on its own edge', (tester) async {
      final (_, slow) = await pumpPrints(tester);
      await tester.tap(key('log-search'));
      await tester.pumpAndSettle();
      final box = tester.getRect(key('log-search-box'));
      final first = tester.getRect(key('print:t5'));
      expect(tester.widget<TextField>(key('log-search-box')).decoration!.labelText, isNull);

      slow.away = (_) => true;
      await readAgain(tester);
      expect(tester.widget<TextField>(key('log-search-box')).decoration!.labelText, 'The hub is not answering');
      expect(barColor(tester), troubleColor(tester));
      expect(tester.getRect(key('log-search-box')), box);
      expect(tester.getRect(key('print:t5')), first);

      slow.away = (_) => false;
      await readAgain(tester);
      expect(tester.widget<TextField>(key('log-search-box')).decoration!.labelText, isNull);
      expect(barColor(tester), isNull);
      expect(tester.getRect(key('log-search-box')), box);

      // what a hub refuses: the edge of a box has room for what is wrong, not for what to do about it
      slow.refuse = (_) => turnedAway(401, 'Not now');
      await readAgain(tester);
      expect(tester.widget<TextField>(key('log-search-box')).decoration!.labelText, "The manager's hour here is over");
      expect(tester.getRect(key('log-search-box')), box);
      expect(tester.getRect(key('print:t5')), first);
      await stop(tester);
    });
  });
}
