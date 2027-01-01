import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/setting_search.dart' show Spot;

import 'back_by_itself_test.dart' show findTheHub, loseTheHub;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show slowTerminal;

/// How a terminal's Settings opens (docs/nothing-shifts.md, "How a screen opens").
///
/// The page asks the hub for five things as it opens. It was drawn before any of them was there: "Asking the hub…"
/// stood in four places for a moment, "Not enrolled: the hub knows this screen by its name alone." before the hub had
/// been asked, and with a printer for bills everything from "Screen role & opening" down moved by 131 points. It is
/// drawn once now, when the answers are there. It may not wait where no hub answers: this is the page where the hub's
/// address is put right.
void main() {
  final page = find.byKey(const ValueKey('terminal:device'));
  final reading = find.byType(ExpressiveLoadingIndicator);
  Finder row(String key) => find.byKey(ValueKey(key), skipOffstage: false);

  Future<(Terminal, Near)> opened(
    WidgetTester tester, {
    void Function(Near near)? but,
    bool signedIn = true,
    Spot? spot,
  }) async {
    final near = Near();
    final t = await terminal(tester, near: near);
    but?.call(near);
    if (signedIn) {
      final health = t.api.health();
      await tester.pump(const Duration(milliseconds: 20));
      await health;
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: SettingsScreen(settings: t.settings, api: t.api, spot: spot),
      ),
    );
    return (t, near);
  }

  testWidgets('it waits for its answers, and is drawn once', (tester) async {
    final (_, near) = await opened(tester);
    expect(page, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(page, findsOneWidget);
    expect(reading, findsNothing);
    expect(find.textContaining('Asking the hub', skipOffstage: false), findsNothing);
    expect(near.out, 0);
    await stop(tester);
  });

  testWidgets('one slow answer holds it for a second at the most, and comes into its own line', (tester) async {
    final (_, near) = await opened(
      tester,
      but: (near) => near.took = (path) => Duration(milliseconds: path == '/print/stations' ? 1800 : 10),
    );
    await tester.pump(const Duration(milliseconds: 900));
    expect((page.evaluate().length, reading.evaluate().length), (0, 1));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect((page.evaluate().length, reading.evaluate().length), (1, 0));
    expect(find.textContaining('Asking the hub for the stations', skipOffstage: false), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(near.out, 0);
    expect(find.textContaining('Asking the hub', skipOffstage: false), findsNothing);
    await stop(tester);
  });

  testWidgets('with no hub answering it is there from the first frame, and no call that fails moves a row', (
    tester,
  ) async {
    final (t, _) = await opened(tester, but: (near) => near.hub.down = true, signedIn: false);
    expect(t.api.connection.value.isOnline, isFalse);
    expect((page.evaluate().length, reading.evaluate().length), (1, 0));
    final rows = find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey(:final String value) => value.startsWith('terminal:'),
        _ => false,
      },
      skipOffstage: false,
    );
    List<String> places() => [
      for (final row in rows.evaluate())
        '${row.widget.key}: ${tester.getRect(find.byElementPredicate((element) => element == row, skipOffstage: false))}',
    ];
    final was = places();
    expect(was.length, greaterThan(12));
    await tester.pump(const Duration(seconds: 3));
    expect(places(), was);
    expect(find.textContaining('Asking the hub', skipOffstage: false), findsNothing);
    await stop(tester);
  });

  testWidgets('what the hub did not say is asked for again when it is back, and nothing else', (tester) async {
    for (final given in [true, false]) {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      final asked = <String>[];
      slow.refuse = (url) {
        asked.add(url.path);
        return !given && url.path == '/faces/status' ? turnedAway(500, null) : null;
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      expect(asked, contains('/faces/status'));
      await loseTheHub(t, slow);
      asked.clear();
      await findTheHub(t, slow);
      await tester.pump(const Duration(seconds: 3));
      expect(asked.where((path) => path == '/faces/status'), hasLength(given ? 0 : 1));
      await stop(tester);
    }
  });

  group('the printers for bills', () {
    final bills = row('terminal:bill-printer'), chip = row('settings-bill-at:p2');
    Finder said(String words) => find.descendant(of: bills, matching: find.text(words, skipOffstage: false));

    testWidgets('an answer that was lost leaves their row, with why, and they come when the hub is back', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (url) => url.path == '/settings/bill' ? turnedAway(500, null) : null;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      expect(said('The bill printers could not be read. Something went wrong on the hub.'), findsOneWidget);
      expect(chip, findsNothing);
      await loseTheHub(t, slow);
      slow.refuse = (_) => null;
      await findTheHub(t, slow);
      await tester.pump(const Duration(seconds: 3));
      expect(chip, findsOneWidget);
      expect(find.textContaining('could not be read', skipOffstage: false), findsNothing);
      await stop(tester);
    });

    testWidgets('where no hub answers the row is there from the first frame, and nothing under it moves', (
      tester,
    ) async {
      await opened(tester, but: (near) => near.hub.down = true, signedIn: false);
      double under() => tester.getTopLeft(row('standby-role-selector')).dy;
      final was = under();
      final why = said('The bill printers could not be read. The hub is not answering.');
      expect(why, findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(why, findsOneWidget);
      expect(under(), was);
      await stop(tester);
    });

    testWidgets('a hub that names none, and one from before them, have no such row', (tester) async {
      for (final none in [true, false]) {
        await opened(
          tester,
          but: (near) => near.hub.bill = none ? {...near.hub.bill!, 'printers': const <Object>[]} : null,
        );
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
        expect(page, findsOneWidget);
        expect(bills, findsNothing);
        await stop(tester);
      }
    });

    testWidgets('the search finds the row wherever it stands, and only there', (tester) async {
      Future<Finder> found() async {
        await tester.tap(row('settings-search'));
        await tester.pump();
        await tester.enterText(row('location-search-box'), 'bills printed');
        await tester.pump();
        return row('found:terminal:bill-printer');
      }

      await opened(tester, but: (near) => near.hub.down = true, signedIn: false);
      expect(await found(), findsOneWidget, reason: 'it says there why nobody can tell the printers');
      await stop(tester);
      await opened(tester, but: (near) => near.hub.bill = {...near.hub.bill!, 'printers': const <Object>[]});
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      expect(await found(), findsNothing);
      await stop(tester);
    });

    testWidgets('and where that is said late, the row that stood there says so and stays', (tester) async {
      await opened(
        tester,
        but: (near) {
          near.hub.bill = {...near.hub.bill!, 'printers': const <Object>[]};
          near.took = (path) => Duration(milliseconds: path == '/settings/bill' ? 1800 : 10);
        },
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();
      expect(said('Asking the hub for the bill printers…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      expect(said('No printer is named for bills yet.'), findsOneWidget);
      await stop(tester);
    });
  });

  testWidgets('opened at one of its rows, it comes up there', (tester) async {
    await opened(tester, spot: const Spot.key('terminal:sign-out-after-send'));
    expect(row('terminal:sign-out-after-send'), findsNothing);
    await tester.pumpAndSettle();
    final at = tester.getRect(row('terminal:sign-out-after-send'));
    expect((at.top >= 0, at.bottom <= 800), (true, true), reason: '$at');
    await stop(tester);
  });
}
