import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/print_log_screen.dart';
import 'package:pos_app/screens/read_bar.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart';
import 'guests_report_test.dart' show linda, lindaClosely, year;
import 'hub.dart';
import 'lost_call_test.dart' show Road, Screen, hub, hub2;
import 'phone_test.dart' show FakeStack;
import 'print_log_test.dart' as log;
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;

/// After an outage every screen comes back by itself (docs/one-look.md, "A place the hub could not fill").
///
/// The owner, 2026-12-24: "If something does break, break gracefully and fully recover." The screens of the
/// floor did. Tried on 2026-12-27 on all of them, 27 of 57 went on saying "The hub is not answering" long after
/// it did: Sales, Today, the day report, Location, Printers, the menu editor. They had asked once, and waited
/// for somebody to press Try again.

/// Two calls nothing answers: from then on the terminal says that its hub is away.
Future<void> loseTheHub(Terminal t, Slow slow) async {
  slow.away = (_) => true;
  await lostCall(t);
  await lostCall(t);
  expect(t.api.connection.value.isOnline, isFalse);
}

Future<void> lostCall(Terminal t) async {
  try {
    await t.api.health();
    fail('a hub answered');
  } on ApiException catch (err) {
    expect(err.status, isNull);
  }
}

/// The hub is back, and some call of this terminal's finds it.
Future<void> findTheHub(Terminal t, Slow slow) async {
  slow.away = (_) => false;
  await t.api.health();
  expect(t.api.connection.value.isOnline, isTrue);
}

Future<void> moments(WidgetTester tester, Duration time) async {
  for (var spent = Duration.zero; spent < time; spent += const Duration(milliseconds: 500)) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// What stands on the screen that says it was not read.
List<String> notRead(WidgetTester tester, {bool? older}) => [
  for (final place in tester.widgetList<NotRead>(find.byType(NotRead)))
    if (older == null || place.older == older) place.words,
];

/// Every line on the screen that says so, in a place that was not filled or at the edge of one that was.
List<String> saidAway(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.bySubtype<Text>()))
    if (text.data ?? text.textSpan?.toPlainText() case final words?
        when words.contains(RegExp(r'not answering|may be behind|could not be read\.')))
      words,
];

/// The one scene whose hub is older by what it is filled with, for as long as it is looked at.
const alwaysOlder = 'points by hand on an older hub';

/// [scene] as the app shows it.
Future<void> shows(WidgetTester tester, Scene scene, Terminal t) async {
  scene.fill?.call(t.hub);
  tester.view.physicalSize = tabletSide.size;
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey(scene.name),
      theme: PosTheme.light(),
      builder: (context, child) => HubLink(api: t.api, child: child!),
      home: scene.screen(t),
    ),
  );
  await moments(tester, const Duration(seconds: 3));
}

int turning(WidgetTester tester) => [
  ExpressiveLoadingIndicator,
  CircularProgressIndicator,
].fold(0, (sum, kind) => sum + find.byType(kind).evaluate().length);

void main() {
  group('a place that could not be read', () {
    /// It stands on a screen of the app, not given for [why] or because it was [lost]; how often it asked is counted in
    /// the list handed back. With [drawn], that same place drawn again.
    Future<List<int>> stands(
      WidgetTester tester,
      Terminal t, {
      bool lost = false,
      bool again = true,
      List<int>? drawn,
      Unread? why,
      String where = 'a page',
    }) async {
      final notGiven = why ?? Unread('The sales could not be read.', lost: lost);
      final asked = drawn ?? <int>[];
      void ask() => asked.add(asked.length);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: where != 'a bar'
                  ? null
                  : readBar(context, 'Sales', prefix: 'sales', failed: notGiven, onRead: ask),
              body: switch (where) {
                'a bar' => null,
                'a box' => BoxNotRead(why: notGiven, onAgain: ask),
                'a row' => NotRead.line(notGiven, onAgain: ask),
                _ => NotRead.because(notGiven, onAgain: again ? ask : null),
              },
            ),
          ),
        ),
      );
      return asked;
    }

    testWidgets('asks again by itself when a hub answers again, once', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      await loseTheHub(t, slow);
      final asked = await stands(tester, t);
      await moments(tester, const Duration(minutes: 2));
      await lostCall(t);
      expect(asked, isEmpty, reason: 'no hub answers: there is nobody to ask');
      await findTheHub(t, slow);
      expect(asked, hasLength(1));
      await t.api.health();
      await moments(tester, const Duration(minutes: 2));
      expect(asked, hasLength(1));
      // the next outage is another one
      await loseTheHub(t, slow);
      await findTheHub(t, slow);
      expect(asked, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      await loseTheHub(t, slow);
      await findTheHub(t, slow);
      expect(asked, hasLength(2), reason: 'it stands nowhere any more');
    });

    testWidgets('whose one call was lost on the way, with the hub there, asks again two seconds later', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (_) => true;
      await lostCall(t);
      slow.away = (_) => false;
      expect(t.api.connection.value.isOnline, isTrue, reason: 'one lost call is no outage');
      final asked = await stands(tester, t, lost: true);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(asked, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(asked, hasLength(1));
      await moments(tester, const Duration(minutes: 2));
      expect(asked, hasLength(1));
    });

    testWidgets('that is drawn again meanwhile asks once, and no later', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (_) => true;
      await lostCall(t);
      slow.away = (_) => false;
      final asked = <int>[];
      for (var i = 0; i < 4; i++) {
        await stands(tester, t, lost: true, drawn: asked);
        await tester.pump(const Duration(milliseconds: 475));
      }
      expect(asked, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(asked, hasLength(1));
      await moments(tester, const Duration(minutes: 2));
      expect(asked, hasLength(1));
    });

    // The screens under it and the phones ask all the while, and are answered: that tells nothing of what this place
    // is missing, which says itself why it was not given.
    for (final where in const ['a page', 'a box', 'a bar', 'a row']) {
      testWidgets('goes by why it was not given, whatever became of other calls since: in $where', (tester) async {
        final (t, slow) = await slowTerminal(tester, (_) => false);
        await t.api.health();
        slow.how = 'Connection closed before full header was received';
        Future<Unread> notGiven(bool Function(Uri) away, http.Response? Function(Uri) refuse) async {
          slow
            ..away = away
            ..refuse = refuse;
          try {
            await t.api.health();
          } on ApiException catch (err) {
            slow
              ..away = ((_) => false)
              ..refuse = ((_) => null);
            return unread(err, 'The sales');
          }
          return fail('a hub answered');
        }

        final lost = await notGiven((_) => true, (_) => null);
        await t.api.health();
        final asked = await stands(tester, t, why: lost, where: where);
        await moments(tester, const Duration(seconds: 2));
        expect(asked, hasLength(1));
        await tester.pumpWidget(const SizedBox());

        final refused = await notGiven(
          (_) => false,
          (_) => http.Response('{"detail": {"error": "x", "message": "Not now."}}', 409),
        );
        slow.away = (_) => true;
        await lostCall(t);
        slow.away = (_) => false;
        final again = await stands(tester, t, why: refused, where: where);
        await moments(tester, const Duration(minutes: 2));
        expect(again, isEmpty, reason: 'the hub would say the same');
      });
    }

    testWidgets('that is read once the hub is back, and loses that call as well, asks once more', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      await loseTheHub(t, slow);
      final asked = await stands(tester, t, lost: true);
      await findTheHub(t, slow);
      expect(asked, hasLength(1));
      // a hub that has just started is slow: that read is lost, and the screen says so where it stands
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (_) => true;
      await lostCall(t);
      slow.away = (_) => false;
      await stands(tester, t, lost: true, drawn: asked);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(asked, hasLength(1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(asked, hasLength(2));
      // and that one the hub would not give
      await stands(tester, t, drawn: asked);
      await moments(tester, const Duration(minutes: 2));
      expect(asked, hasLength(2));
    });

    testWidgets('whose one call was the first of an outage waits for its end', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      slow
        ..how = 'Connection closed before full header was received'
        ..away = (_) => true;
      await lostCall(t);
      expect(t.api.connection.value.isOnline, isTrue);
      final asked = await stands(tester, t, lost: true);
      await tester.pump(const Duration(seconds: 1));
      await lostCall(t); // the second in a row: no hub answers
      await moments(tester, const Duration(minutes: 2));
      expect(asked, isEmpty);
      await findTheHub(t, slow);
      expect(asked, hasLength(1));
    });

    testWidgets('because a hub would not give it is asked for again by hand alone', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      slow.refuse = (_) => http.Response('{"detail": {"error": "x", "message": "Not now."}}', 409);
      await expectLater(t.api.health(), throwsA(isA<ApiException>()));
      final asked = await stands(tester, t);
      await moments(tester, const Duration(minutes: 2));
      expect(asked, isEmpty);
    });

    testWidgets('because its hub is too old for it is asked for again when a hub comes back, with no button', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      final asked = await stands(tester, t, why: const Unread('This hub is older than Sales.', older: true));
      expect(find.text('Try again'), findsNothing, reason: 'the same hub would say the same');
      await moments(tester, const Duration(minutes: 2));
      expect(asked, isEmpty);
      await loseTheHub(t, slow);
      await findTheHub(t, slow);
      expect(asked, hasLength(1), reason: 'it was updated, it may be');
    });

    testWidgets('is asked of the other hub when the terminal moves to it', (tester) async {
      final road = Road()..rest[hub2] = 'refused';
      final screen = Screen(road, endpoints: const [hub, hub2]);
      await screen.api.health();
      final asked = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => HubLink(api: screen.api, child: child!),
          home: Scaffold(
            body: NotRead.because(
              const Unread('This hub is older than Today.', older: true),
              onAgain: () => asked.add(asked.length),
            ),
          ),
        ),
      );
      await screen.api.health();
      expect(asked, isEmpty);
      road.rest
        ..[hub] = 'refused'
        ..remove(hub2);
      await screen.api.health();
      expect(screen.api.connection.value.endpoint, hub2);
      expect(asked, hasLength(1), reason: 'the first was too old for it: the other may not be');
      await screen.api.health();
      expect(asked, hasLength(1));
      screen.api.dispose();
    });

    testWidgets('and that nothing can fill is left as it is', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      await loseTheHub(t, slow);
      await stands(tester, t, lost: true, again: false);
      await findTheHub(t, slow);
      expect(tester.takeException(), isNull);
      expect(find.text('Try again'), findsNothing);
    });
  });

  testWidgets('every screen that is opened while no hub answers is there when one does, and nobody touched it', (
    tester,
  ) async {
    final away = <String, List<String>>{}, back = <String, List<String>>{};
    for (final scene in scenes) {
      if (scene.chinese) continue;
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await loseTheHub(t, slow);
      await shows(tester, scene, t);
      if (notRead(tester) case final words when words.isNotEmpty) away[scene.name] = words;
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 4));
      final still = [
        ...notRead(tester),
        ...saidAway(tester),
        if (turning(tester) case final marks when marks > 0) '$marks reading still',
      ];
      if (still.isNotEmpty && scene.name != alwaysOlder) back[scene.name] = still;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(back, isEmpty, reason: listed(back));
    expect(away.length, greaterThan(30), reason: 'most screens have nothing to show in an outage: ${away.keys}');
  });

  // What was read stays up through an outage, and the edge of the screen says so. A list that asks the hub every half
  // minute, and a page that asks when somebody presses, went on saying it with the hub back.
  testWidgets('every screen that was up through an outage says no more of it a moment after a hub is back', (
    tester,
  ) async {
    final said = <String, List<String>>{}, still = <String, List<String>>{};
    for (final scene in scenes) {
      if (scene.chinese || scene.name == alwaysOlder) continue;
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await shows(tester, scene, t);
      await loseTheHub(t, slow);
      final again = find.byIcon(Icons.refresh).hitTestable();
      if (again.evaluate().isNotEmpty) await tester.tap(again.first);
      await moments(tester, const Duration(seconds: 40));
      if (saidAway(tester) case final words when words.isNotEmpty) said[scene.name] = words;
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 4));
      if (saidAway(tester) case final words when words.isNotEmpty) still[scene.name] = words;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(still, isEmpty, reason: listed(still));
    expect(said.length, greaterThan(25), reason: 'which said so: ${said.keys}');
  });

  // Two such places stand in a row that is opened, and stayed after the outage: each said why in a line of its own,
  // with a button of its own beside it.
  group('a row that was opened while no hub answers is filled when one does:', () {
    Future<void> open(WidgetTester tester, Terminal t, Widget screen) => tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        builder: (context, child) => HubLink(api: t.api, child: child!),
        home: screen,
      ),
    );

    testWidgets("a guest's visits", (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub
        ..guests = year()
        ..guestDetails = {linda: lindaClosely()};
      await open(tester, t, GuestsScreen(api: t.api, token: 'tok-admin'));
      await tester.pumpAndSettle();
      await loseTheHub(t, slow);
      await tester.tap(find.byKey(const ValueKey('guest-row:$linda')));
      await tester.pumpAndSettle();
      expect(notRead(tester), ['The visits could not be read. The hub is not answering.']);
      // what the list knows of them is still there
      expect(find.byKey(const ValueKey('guest-dish:$linda:Egg roll')), findsOneWidget);
      await findTheHub(t, slow);
      await tester.pumpAndSettle();
      expect(notRead(tester), isEmpty);
      expect(find.byKey(const ValueKey('guest-visit:$linda:l5')), findsOneWidget);
    });

    testWidgets('the paper of a print', (tester) async {
      tester.view.physicalSize = const Size(700, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (t, slow) = await slowTerminal(tester, (_) => false);
      log.evening(t.hub);
      await open(tester, t, PrintLogScreen(api: t.api, token: 'tok-admin', now: log.now));
      await tester.pumpAndSettle();
      await loseTheHub(t, slow);
      await tester.tap(find.byKey(const ValueKey('print-row:t1')));
      await moments(tester, const Duration(seconds: 3));
      expect(notRead(tester), ['This paper could not be read. The hub is not answering.']);
      await findTheHub(t, slow);
      await tester.pumpAndSettle();
      expect(notRead(tester), isEmpty);
      expect(find.byKey(const ValueKey('paper:t1')), findsOneWidget);
      await stop(tester);
    });
  });

  // The app is rebuilt before the hub is updated: a new screen says "This hub is older than ...". The update then
  // restarts the hub, and whoever stands in front of that screen is waiting for just this.
  testWidgets('every screen that said its hub is too old is there once that hub was updated', (tester) async {
    final older = <String, List<String>>{}, back = <String, List<String>>{};
    for (final scene in scenes) {
      if (scene.chinese || scene.name == alwaysOlder) continue;
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (url) => url.path == '/health' ? null : http.Response('{"detail": "Not Found"}', 404);
      await shows(tester, scene, t);
      if (notRead(tester, older: true) case final words when words.isNotEmpty) older[scene.name] = words;
      await loseTheHub(t, slow);
      await moments(tester, const Duration(seconds: 3));
      slow.refuse = (_) => null;
      await findTheHub(t, slow);
      await moments(tester, const Duration(seconds: 4));
      if (notRead(tester) case final words when words.isNotEmpty) back[scene.name] = words;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(back, isEmpty, reason: listed(back));
    expect(older.length, greaterThan(10), reason: 'which say so: ${older.keys}');
  });

  testWidgets('the app tells every screen and box of its hub', (tester) async {
    final (t, slow) = await slowTerminal(tester, (_) => false);
    await tester.pumpWidget(
      PosApp(
        settings: t.settings,
        api: t.api,
        outbox: t.outbox,
        session: t.session,
        camera: NoCamera(),
        photos: t.photos,
        relay: PrintRelay(t.api, t.settings),
        phone: PhoneClient(FakeStack()),
        deskPhones: DeskPhoneWatcher(t.api, t.settings),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(HubLink.of(tester.element(find.byType(Navigator).first)), same(t.api));
    await loseTheHub(t, slow);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
